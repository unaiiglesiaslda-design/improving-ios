import SwiftUI

// MARK: - Cardio & Strength Metric Detail Sheet (All 7 Fitness Subscreens — Nordic Light & OLED Dark)

struct CardioMetricDetailScreen: View {
    var store: ImprovingStore
    let route: CardioMetricRoute
    let onBack: () -> Void
    var onOpenWorkout: ((EffortEventItem) -> Void)? = nil

    @State private var currentRoute: CardioMetricRoute = .activitiesDuration
    @State private var selectedRange: String = "30 d"
    @State private var windowPageOffset: Int = 0
    @State private var isBarMode: Bool = false
    @State private var selectedActivityFilter: String = "Todas"
    @State private var showActivitySearch: Bool = false
    @State private var activitySearchQuery: String = ""
    @State private var selectedActivityKpi: Int = 0 // 0=Dur, 1=Dist, 2=Elev, 3=Kcal, 4=Pace, 5=Speed, 6=HR, 7=Power, 8=Cadence
    @State private var selectedStrengthKpi: Int = 0 // 0=Series, 1=Volumen, 2=Carga
    @State private var sortNewestFirst: Bool = true
    @State private var selectedZoneIdx: Int = 1
    @State private var muscleModeTab: Int = 2 // 0=Volumen total, 1=Carga muscular, 2=Frescura muscular
    @State private var muscleStateFilter: MuscleFreshnessState? = nil
    @State private var muscleDateOffset: Int = 0
    @State private var selectedMuscleDropdown: String = "Todos los músculos"
    @State private var insightExpanded: Bool = false

    private var spanDays: Int {
        FitnessRangeControlBar.spanDays(for: selectedRange, anchorDate: store.selectedDate)
    }

    private var windowDates: (start: Date, end: Date, prevStart: Date, prevEnd: Date, isos: [String], prevIsos: [String], shortLabels: [String], rangeTitle: String) {
        let cal = Calendar.current
        let anchor = cal.startOfDay(for: store.selectedDate)
        let end = cal.date(byAdding: .day, value: -(windowPageOffset * spanDays), to: anchor) ?? anchor
        let start = cal.date(byAdding: .day, value: -(spanDays - 1), to: end) ?? end
        let prevEnd = cal.date(byAdding: .day, value: -1, to: start) ?? start
        let prevStart = cal.date(byAdding: .day, value: -(spanDays - 1), to: prevEnd) ?? prevEnd

        let shortFmt = spanDays >= 180 ? AppFormatters.shortMonthYYEs : AppFormatters.dMMM
        let headerFmt = AppFormatters.dMMM
        let yearFmt = AppFormatters.dMMMyyyy

        var isos: [String] = []
        var prevIsos: [String] = []
        var labels: [String] = []
        for i in 0..<spanDays {
            if let d = cal.date(byAdding: .day, value: i, to: start) {
                isos.append(store.isoFormatter.string(from: d))
                labels.append(shortFmt.string(from: d).replacingOccurrences(of: ".", with: ""))
            }
            if let pd = cal.date(byAdding: .day, value: i, to: prevStart) {
                prevIsos.append(store.isoFormatter.string(from: pd))
            }
        }
        let rTitle = "\(headerFmt.string(from: start).replacingOccurrences(of: ".", with: "")) – \(yearFmt.string(from: end).replacingOccurrences(of: ".", with: ""))"
        return (start, end, prevStart, prevEnd, isos, prevIsos, labels, rTitle)
    }

    private var availableActivityNames: [String] {
        let names = Set(store.activeHistory.values.flatMap { $0.workouts.map(\.title) })
        return ["Todas"] + names.sorted()
    }

    private func filterWorkouts(_ list: [EffortEventItem]) -> [EffortEventItem] {
        if selectedActivityFilter == "Todas" { return list }
        return list.filter { $0.title == selectedActivityFilter }
    }

    private func formatHMS(_ mins: Int) -> String {
        String(format: "%d:%02d:00", mins / 60, mins % 60)
    }

    private func formatShortDate(_ iso: String) -> String {
        guard let d = store.isoFormatter.date(from: iso) else { return iso }
        return AppFormatters.dMMMyyyy.string(from: d).replacingOccurrences(of: ".", with: "")
    }

    private func groupWorkoutsByMonth(_ items: [(iso: String, workout: EffortEventItem)]) -> [(monthTitle: String, items: [EffortEventItem])] {
        let mFmt = AppFormatters.monthDeYearEs

        let ordered = sortNewestFirst
            ? items.sorted { ($0.iso, $0.workout.timeRange) > ($1.iso, $1.workout.timeRange) }
            : items.sorted { ($0.iso, $0.workout.timeRange) < ($1.iso, $1.workout.timeRange) }

        var groups: [(String, [EffortEventItem])] = []
        for entry in ordered {
            let key: String = {
                if let d = store.isoFormatter.date(from: entry.iso) {
                    let raw = mFmt.string(from: d).lowercased()
                    return raw.prefix(1).uppercased() + raw.dropFirst()
                }
                return entry.iso
            }()
            if let last = groups.last, last.0 == key {
                groups[groups.count - 1].1.append(entry.workout)
            } else {
                groups.append((key, [entry.workout]))
            }
        }
        return groups
    }

    private func semanticMuscleColor(_ state: MuscleFreshnessState) -> Color {
        switch state {
        case .recovered: return DetailSemanticColors.recoveryGreen
        case .fatigued: return DetailSemanticColors.strainWarm
        case .exhausted: return DetailSemanticColors.hrCoral
        case .calibrating: return AiRedesignPalette.textMuted
        }
    }

    var body: some View {
        Group {
            switch currentRoute {
            case .activitiesDuration, .activitiesEnergy:
                activitiesOverviewView
            case .vo2Max:
                vo2MaxDetailView
            case .hrRecovery:
                hrRecoveryDetailView
            case .cardioFocus:
                cardioFocusDetailView
            case .hrZones:
                hrZonesDetailView
            case .strengthSets, .strengthVolume:
                strengthOverviewView
            case .muscleGroups:
                muscleGroupsDetailView
            }
        }
        .onAppear {
            currentRoute = route
            if route == .activitiesEnergy { selectedActivityKpi = 3 }
            else if route == .activitiesDuration { selectedActivityKpi = 0 }
            else if route == .strengthVolume { selectedStrengthKpi = 1 }
            else if route == .strengthSets { selectedStrengthKpi = 0 }
        }
        .onChange(of: currentRoute) { _, _ in
            insightExpanded = false
        }
    }

    // MARK: - 3A. Todas las actividades

    private var activitiesOverviewView: some View {
        let win = windowDates
        let curWorkoutsDated: [(iso: String, workout: EffortEventItem)] = win.isos.flatMap { iso in
            filterWorkouts(store.activeHistory[iso]?.workouts ?? []).map { (iso, $0) }
        }
        let prevWorkoutsDated: [(iso: String, workout: EffortEventItem)] = win.prevIsos.flatMap { iso in
            filterWorkouts(store.activeHistory[iso]?.workouts ?? []).map { (iso, $0) }
        }

        let curDur = curWorkoutsDated.reduce(0) { $0 + $1.workout.durationMin }
        let prevDur = prevWorkoutsDated.reduce(0) { $0 + $1.workout.durationMin }
        let curDist = curWorkoutsDated.compactMap(\.workout.distanceKm).reduce(0, +)
        let prevDist = prevWorkoutsDated.compactMap(\.workout.distanceKm).reduce(0, +)
        let includeDayAggregates = (selectedActivityFilter == "Todas")
        let curElev: Double = win.isos.reduce(0.0) { acc, iso in
            let ws = filterWorkouts(store.activeHistory[iso]?.workouts ?? [])
            let wElev = ws.compactMap(\.elevationM).reduce(0, +)
            if wElev > 0 { return acc + wElev }
            return acc + (includeDayAggregates ? (store.activeHistory[iso]?.elevationM ?? 0) : 0)
        }
        let prevElev: Double = win.prevIsos.reduce(0.0) { acc, iso in
            let ws = filterWorkouts(store.activeHistory[iso]?.workouts ?? [])
            let wElev = ws.compactMap(\.elevationM).reduce(0, +)
            if wElev > 0 { return acc + wElev }
            return acc + (includeDayAggregates ? (store.activeHistory[iso]?.elevationM ?? 0) : 0)
        }
        let curKcal = curWorkoutsDated.reduce(0) { $0 + $1.workout.kcal }
        let prevKcal = prevWorkoutsDated.reduce(0) { $0 + $1.workout.kcal }

        let distWorkouts = curWorkoutsDated.filter { ($0.workout.distanceKm ?? 0) > 0.05 }
        let distKmSum = distWorkouts.compactMap(\.workout.distanceKm).reduce(0, +)
        let distMinSum = Double(distWorkouts.reduce(0) { $0 + $1.workout.durationMin })
        let paceMinPerKm: Double? = distKmSum > 0.1 ? (distMinSum / distKmSum) : nil
        let speedKmh: Double? = distMinSum > 0.5 && distKmSum > 0.1 ? (distKmSum / (distMinSum / 60.0)) : nil

        let hrVals = curWorkoutsDated.map(\.workout.avgHrBpm).filter { $0 > 0 }
        let avgWorkoutHr: Int? = hrVals.isEmpty ? nil : Int((Double(hrVals.reduce(0, +)) / Double(hrVals.count)).rounded())
        let wPowerVals = curWorkoutsDated.compactMap(\.workout.avgPowerW)
        let powerVals = !wPowerVals.isEmpty ? wPowerVals : (includeDayAggregates ? win.isos.compactMap { store.activeHistory[$0]?.avgPowerW } : [])
        let avgPower: Double? = powerVals.isEmpty ? nil : (powerVals.reduce(0, +) / Double(powerVals.count))
        let wCadVals = curWorkoutsDated.compactMap(\.workout.avgCadenceRpm)
        let cadVals = !wCadVals.isEmpty ? wCadVals : (includeDayAggregates ? win.isos.compactMap { store.activeHistory[$0]?.avgCadenceRpm } : [])
        let avgCadence: Double? = cadVals.isEmpty ? nil : (cadVals.reduce(0, +) / Double(cadVals.count))

        func kpiDayValue(iso: String) -> Double {
            let ws = filterWorkouts(store.activeHistory[iso]?.workouts ?? [])
            switch selectedActivityKpi {
            case 0:
                return Double(ws.reduce(0) { $0 + $1.durationMin }) / 60.0
            case 1:
                return ws.compactMap(\.distanceKm).reduce(0, +)
            case 2:
                let wEl = ws.compactMap(\.elevationM).reduce(0, +)
                if wEl > 0 { return wEl }
                return includeDayAggregates ? (store.activeHistory[iso]?.elevationM ?? 0) : 0
            case 3:
                return Double(ws.reduce(0) { $0 + $1.kcal })
            case 4:
                let dWs = ws.filter { ($0.distanceKm ?? 0) > 0.05 }
                let km = dWs.compactMap(\.distanceKm).reduce(0, +)
                let mins = Double(dWs.reduce(0) { $0 + $1.durationMin })
                return km > 0.05 ? (mins / km) : 0
            case 5:
                let dWs = ws.filter { ($0.distanceKm ?? 0) > 0.05 }
                let km = dWs.compactMap(\.distanceKm).reduce(0, +)
                let hrs = Double(dWs.reduce(0) { $0 + $1.durationMin }) / 60.0
                return hrs > 0.01 && km > 0.05 ? (km / hrs) : 0
            case 6:
                let hs = ws.map(\.avgHrBpm).filter { $0 > 0 }
                return hs.isEmpty ? 0 : Double(hs.reduce(0, +)) / Double(hs.count)
            case 7:
                let wPs = ws.compactMap(\.avgPowerW)
                let ps = !wPs.isEmpty ? wPs : (includeDayAggregates ? (store.activeHistory[iso]?.avgPowerW.map { [$0] } ?? []) : [])
                return ps.isEmpty ? 0 : (ps.reduce(0, +) / Double(ps.count))
            case 8:
                let wCs = ws.compactMap(\.avgCadenceRpm)
                let cs = !wCs.isEmpty ? wCs : (includeDayAggregates ? (store.activeHistory[iso]?.avgCadenceRpm.map { [$0] } ?? []) : [])
                return cs.isEmpty ? 0 : (cs.reduce(0, +) / Double(cs.count))
            default:
                return Double(ws.reduce(0) { $0 + $1.durationMin }) / 60.0
            }
        }
        let dailyCur: [Double] = win.isos.map { kpiDayValue(iso: $0) }
        let dailyPrev: [Double] = win.prevIsos.map { kpiDayValue(iso: $0) }

        let chartFormatter: (Double) -> String = { v in
            switch selectedActivityKpi {
            case 0: return String(format: "%.1fh", locale: Locale(identifier: "es_ES"), v)
            case 1: return String(format: "%.1f km", locale: Locale(identifier: "es_ES"), v)
            case 2: return "\(Int(v.rounded())) m"
            case 3: return "\(Int(v.rounded())) kcal"
            case 4:
                let totalSec = max(Int((v * 60.0).rounded()), 0)
                return String(format: "%d:%02d/km", totalSec / 60, totalSec % 60)
            case 5: return String(format: "%.1f km/h", locale: Locale(identifier: "es_ES"), v)
            case 6: return "\(Int(v.rounded())) ppm"
            case 7: return "\(Int(v.rounded())) W"
            case 8: return "\(Int(v.rounded())) rpm"
            default: return String(format: "%.1fh", locale: Locale(identifier: "es_ES"), v)
            }
        }

        let durDelta = curDur - prevDur
        let distDelta = curDist - prevDist
        let elevDelta = curElev - prevElev
        let kcalDelta = curKcal - prevKcal
        let groupedHistory = groupWorkoutsByMonth(curWorkoutsDated)

        let insightTitle: String = curWorkoutsDated.isEmpty
            ? "Sin actividades registradas"
            : (durDelta >= 0 ? "Un período más activo" : "Menor volumen de actividad")
        let insightShort: String = {
            if curWorkoutsDated.isEmpty {
                return "No constan sesiones en estos \(spanDays) días."
            }
            let sign = durDelta >= 0 ? "+" : "−"
            let dAbs = abs(durDelta)
            let durStr = String(format: "%@%d:%02d h", sign, dAbs / 60, dAbs % 60)
            if abs(distDelta) >= 0.1 {
                let dSign = distDelta >= 0 ? "+" : "−"
                let distStr = String(format: "%@%.2f km", locale: Locale(identifier: "es_ES"), dSign, abs(distDelta))
                return "\(durStr) y \(distStr) frente al período anterior."
            }
            return "\(durStr) y \(curKcal) kcal acumuladas en este período."
        }()
        let insightLong: String = {
            if curWorkoutsDated.isEmpty {
                return "No constan entrenamientos en estos \(spanDays) días. Sincroniza Apple Health o registra tu próxima sesión para ver tu progreso."
            }
            let dAbs = abs(durDelta)
            return "El cambio más destacado fue \(durDelta >= 0 ? "sumar" : "reducir") \(dAbs / 60) h \(dAbs % 60) min frente al período anterior. Acumulaste \(curDur / 60) h \(curDur % 60) min y \(curKcal) kcal en \(curWorkoutsDated.count) sesiones."
        }()

        return ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                // Top Bar
                HStack(spacing: 10) {
                    AiCircleIconButton(systemName: "xmark", size: 38, iconSize: 14, action: onBack)

                    Spacer(minLength: 4)

                    Menu {
                        ForEach(availableActivityNames, id: \.self) { name in
                            Button(name == "Todas" ? "Todas las actividades" : name) {
                                AppHaptics.selection()
                                selectedActivityFilter = name
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Text(selectedActivityFilter == "Todas" ? "Todas las actividades" : selectedActivityFilter)
                                .font(.system(size: 17.5, weight: .bold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.textPrimary)
                                .lineLimit(1)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                        }
                    }

                    Spacer(minLength: 4)

                    Menu {
                        Button("Ordenar más recientes") { sortNewestFirst = true }
                        Button("Ordenar más antiguos") { sortNewestFirst = false }
                        Button(isBarMode ? "Ver línea acumulada" : "Ver barras diarias") { isBarMode.toggle() }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                            .frame(width: 38, height: 38)
                            .background(Circle().fill(AiRedesignPalette.card).shadow(color: AiRedesignPalette.cardShadow, radius: 6, y: 2))
                            .overlay(Circle().strokeBorder(AiRedesignPalette.cardBorder, lineWidth: 0.85))
                    }
                }
                .padding(.top, 8)

                if store.shouldShowEmbeddedAiMessages {
                    metricInsightBanner(
                        icon: "sparkles",
                        iconTint: AiRedesignPalette.primaryAccent,
                        iconBg: AiRedesignPalette.bluePillBg,
                        title: insightTitle,
                        shortText: insightShort,
                        longText: insightLong
                    )
                }

                // Main Unified Analytics Card
                AiSurfaceCard(cornerRadius: 22) {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(alignment: .top, spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(win.rangeTitle)
                                    .font(.system(size: 14.5, weight: .bold, design: .rounded))
                                    .foregroundColor(AiRedesignPalette.textPrimary)
                                Text("Período actual frente al anterior")
                                    .font(ImprovingFont.caption(12))
                                    .foregroundColor(AiRedesignPalette.textSecondary)
                            }
                            Spacer(minLength: 8)
                            barLineToggleControl
                        }

                        // Horizontally Scrollable 9 KPI Cards
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                activityKpiCard(
                                    idx: 0, title: "Duración total",
                                    value: curDur > 0 ? formatHMS(curDur) : "Sin datos",
                                    deltaText: curDur > 0 ? formatHMS(abs(durDelta)) : nil,
                                    isUp: durDelta >= 0
                                )
                                activityKpiCard(
                                    idx: 1, title: "Distancia",
                                    value: curDist > 0 ? String(format: "%.2f km", locale: Locale(identifier: "es_ES"), curDist) : "Sin datos",
                                    deltaText: curDist > 0 ? String(format: "%.2f km", locale: Locale(identifier: "es_ES"), abs(distDelta)) : nil,
                                    isUp: distDelta >= 0
                                )
                                activityKpiCard(
                                    idx: 3, title: "Energía",
                                    value: curKcal > 0 ? "\(curKcal) kcal" : "Sin datos",
                                    deltaText: curKcal > 0 ? "\(abs(kcalDelta)) kcal" : nil,
                                    isUp: kcalDelta >= 0
                                )
                                activityKpiCard(
                                    idx: 2, title: "Desnivel",
                                    value: curElev > 0 ? "\(Int(curElev.rounded())) m" : "Sin datos",
                                    deltaText: curElev > 0 ? "\(Int(abs(elevDelta).rounded())) m" : nil,
                                    isUp: elevDelta >= 0
                                )
                                activityKpiCard(
                                    idx: 4, title: "Ritmo",
                                    value: paceMinPerKm.map { p in
                                        let m = Int(p)
                                        let s = Int(((p - Double(m)) * 60.0).rounded())
                                        return String(format: "%d:%02d /km", m, min(s, 59))
                                    } ?? "Sin datos",
                                    deltaText: nil, isUp: true
                                )
                                activityKpiCard(
                                    idx: 5, title: "Velocidad",
                                    value: speedKmh.map { String(format: "%.1f km/h", locale: Locale(identifier: "es_ES"), $0) } ?? "Sin datos",
                                    deltaText: nil, isUp: true
                                )
                                activityKpiCard(
                                    idx: 6, title: "FC media",
                                    value: avgWorkoutHr.map { "\($0) ppm" } ?? "Sin datos",
                                    deltaText: nil, isUp: true
                                )
                                activityKpiCard(
                                    idx: 7, title: "Potencia",
                                    value: avgPower.map { "\(Int($0.rounded())) W" } ?? "Sin datos",
                                    deltaText: nil, isUp: true
                                )
                                activityKpiCard(
                                    idx: 8, title: "Cadencia",
                                    value: avgCadence.map { "\(Int($0.rounded())) rpm" } ?? "Sin datos",
                                    deltaText: nil, isUp: true
                                )
                            }
                        }

                        ActivityComparisonBarOrLineChart(
                            dailyCurrent: dailyCur,
                            dailyPrevious: dailyPrev,
                            dateLabels: win.shortLabels,
                            isBarMode: isBarMode,
                            accentStart: DetailSemanticColors.sleepBlue,
                            accentEnd: AiRedesignPalette.primaryAccent,
                            valueFormatter: chartFormatter,
                            height: 158,
                            isCumulativeInLineMode: selectedActivityKpi < 4
                        )

                        FitnessRangeControlBar(
                            selectedRange: $selectedRange,
                            canStepBackward: true,
                            canStepForward: windowPageOffset > 0,
                            onStepBackward: { windowPageOffset += 1 },
                            onStepForward: { windowPageOffset = max(0, windowPageOffset - 1) },
                            onRangeChanged: { windowPageOffset = 0 }
                        )
                    }
                    .padding(16)
                }

                // Monthly Grouped Activity History
                HStack {
                    Text("Historial de actividad")
                        .font(.system(size: 17.5, weight: .bold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                    Spacer()
                    AiCircleIconButton(systemName: "arrow.up.arrow.down", size: 34, iconSize: 12.5) {
                        AppHaptics.selection()
                        sortNewestFirst.toggle()
                    }
                }
                .padding(.top, 4)

                if groupedHistory.isEmpty {
                    AiSurfaceCard(cornerRadius: 20) {
                        Text("No hay entrenamientos registrados en este período. Sincroniza Apple Health o registra tu próxima sesión.")
                            .font(ImprovingFont.body(13.5))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(16)
                    }
                } else {
                    ForEach(groupedHistory, id: \.monthTitle) { group in
                        Text(group.monthTitle)
                            .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                            .padding(.top, 2)

                        VStack(spacing: 10) {
                            ForEach(group.items) { w in
                                Button {
                                    AppHaptics.selection()
                                    onOpenWorkout?(w)
                                } label: {
                                    FitnessActivityHistoryRow(workout: w)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 40)
        }
        .background(AiRedesignPalette.canvas.ignoresSafeArea())
    }

    private func activityKpiCard(idx: Int, title: String, value: String, deltaText: String?, isUp: Bool) -> some View {
        let active = selectedActivityKpi == idx
        let isNoData = value == "Sin datos"
        return Button {
            AppHaptics.selection()
            selectedActivityKpi = idx
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                Text(title)
                    .font(ImprovingFont.caption(12))
                    .foregroundColor(AiRedesignPalette.textSecondary)
                    .lineLimit(1)
                Text(value)
                    .font(.system(size: isNoData ? 16 : 20, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(isNoData ? AiRedesignPalette.textMuted : AiRedesignPalette.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                if let d = deltaText {
                    HStack(spacing: 4) {
                        Image(systemName: isUp ? "arrow.up" : "arrow.down")
                            .font(.system(size: 10.5, weight: .bold))
                            .foregroundColor(AiRedesignPalette.primaryAccent)
                        Text(d)
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(AiRedesignPalette.primaryAccent)
                    }
                } else {
                    Text("—")
                        .font(ImprovingFont.caption(12))
                        .foregroundColor(AiRedesignPalette.textMuted)
                }
            }
            .frame(width: 146, alignment: .leading)
            .padding(13)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(active ? AiRedesignPalette.card : AiRedesignPalette.nestedTile)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(active ? AiRedesignPalette.primaryAccent.opacity(0.55) : AiRedesignPalette.nestedBorder, lineWidth: active ? 1.2 : 0.7)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - 3B. VO2 máximo Detail Sheet

    private var vo2MaxDetailView: some View {
        let win = windowDates
        let values: [Double?] = win.isos.map { store.activeHistory[$0]?.vo2MaxMlKgMin }
        let rec = store.latestVo2MaxRecord
        let eval = rec.map { WhoopPhysiologyEngine.standardizeVo2Max($0.value, profile: store.userProfile) }
        let trendRows = WhoopPhysiologyEngine.computeMultiPeriodTrendRows(
            history: store.activeHistory,
            anchorDate: store.selectedDate
        ) { $0.vo2MaxMlKgMin }

        let d30 = trendRows.first(where: { $0.label.contains("30") })?.delta ?? trendRows.last?.delta
        let insightTitle: String = {
            guard let e = eval else { return "VO2 máximo pendiente" }
            if (d30 ?? 0) > 0.3 { return "VO2 máximo: mejora gradual" }
            return "VO2 máximo: banda \(e.categoryTitle)"
        }()
        let insightShort: String = {
            guard rec != nil else { return "Realiza caminatas o carreras al aire libre para estimarlo." }
            if let d = d30 {
                return String(format: "%+.1f puntos en los últimos 30 días.", locale: Locale(identifier: "es_ES"), d)
            }
            return eval?.cohortSubtitle ?? "Capacidad aeróbica registrada."
        }()
        let insightLong: String = {
            guard let r = rec, let e = eval else {
                return "Realiza caminatas o carreras al aire libre con Apple Watch o banda compatible para registrar tu VO2 máximo."
            }
            let dTxt = d30.map { String(format: " Varió %+.1f mL/kg·min en 30 días.", locale: Locale(identifier: "es_ES"), $0) } ?? ""
            return "Tu VO2 máximo está en \(String(format: "%.1f", locale: Locale(identifier: "es_ES"), r.value)) dentro de la banda \(e.categoryTitle) (\(e.cohortSubtitle)).\(dTxt)"
        }()

        return ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                standardTopBar(title: "VO2 máximo")

                if store.shouldShowEmbeddedAiMessages {
                    metricInsightBanner(
                        icon: "chart.line.uptrend.xyaxis",
                        iconTint: DetailSemanticColors.recoveryGreen,
                        iconBg: AiRedesignPalette.emeraldPillBg,
                        title: insightTitle,
                        shortText: insightShort,
                        longText: insightLong
                    )
                }

                // Chart + Range Selector Card
                AiSurfaceCard(cornerRadius: 22) {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(rec.map { String(format: "%.1f", locale: Locale(identifier: "es_ES"), $0.value) } ?? "Sin datos")
                                    .font(.system(size: rec != nil ? 34 : 24, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundColor(rec != nil ? AiRedesignPalette.textPrimary : AiRedesignPalette.textMuted)
                                Text(rec.map { formatShortDate($0.dateIso) } ?? formatShortDate(store.selectedDateIso))
                                    .font(ImprovingFont.caption(12.5))
                                    .foregroundColor(AiRedesignPalette.textSecondary)
                            }
                            Spacer()
                            if let e = eval {
                                Text(e.categoryTitle)
                                    .font(.system(size: 13, weight: .bold, design: .rounded))
                                    .foregroundColor(e.activeColor)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 5)
                                    .background(Capsule().fill(e.activeColor.opacity(AiRedesignPalette.isDark ? 0.18 : 0.14)))
                            }
                        }

                        Vo2AmberAreaChart(
                            optionalPoints: values,
                            dates: win.shortLabels,
                            lineStartColor: DetailSemanticColors.strainWarm,
                            lineEndColor: DetailSemanticColors.strainWarm,
                            valueFormatter: { String(format: "%.1f", locale: Locale(identifier: "es_ES"), $0) }
                        )

                        FitnessRangeControlBar(
                            selectedRange: $selectedRange,
                            canStepBackward: true,
                            canStepForward: windowPageOffset > 0,
                            onStepBackward: { windowPageOffset += 1 },
                            onStepForward: { windowPageOffset = max(0, windowPageOffset - 1) },
                            onRangeChanged: { windowPageOffset = 0 }
                        )
                    }
                    .padding(16)
                }

                if let e = eval, let r = rec {
                    FiveSegmentRangeBar(
                        labels: e.labels,
                        activeSegmentIndex: e.activeSegmentIndex,
                        activeColor: e.activeColor,
                        pointerFraction: e.pointerFraction,
                        rangeTitle: e.categoryTitle,
                        subtitle: e.cohortSubtitle,
                        footerDate: "Último dato: \(formatShortDate(r.dateIso))"
                    )
                }

                // Análisis de tendencias
                AiSurfaceCard(cornerRadius: 22) {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("Análisis de tendencias")
                                .font(.system(size: 16.5, weight: .bold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.textPrimary)
                            Spacer()
                            if let r = rec {
                                Text(formatShortDate(r.dateIso))
                                    .font(ImprovingFont.caption(11.5))
                                    .foregroundColor(AiRedesignPalette.textMuted)
                            }
                        }

                        VStack(spacing: 8) {
                            ForEach(trendRows) { row in
                                let trendLabelAndColor: (String, Color) = {
                                    guard let d = row.delta else { return ("Sin datos", AiRedesignPalette.textMuted) }
                                    if d >= 1.5 { return ("Alza sostenida", AiRedesignPalette.primaryAccent) }
                                    if d >= 0.3 { return ("Alza leve", DetailSemanticColors.recoveryGreen) }
                                    if d <= -1.5 { return ("Baja sostenida", DetailSemanticColors.hrCoral) }
                                    if d <= -0.3 { return ("Baja leve", DetailSemanticColors.strainWarm) }
                                    return ("Estable", AiRedesignPalette.textSecondary)
                                }()

                                HStack(spacing: 8) {
                                    Text(row.label)
                                        .font(ImprovingFont.caption(13.5))
                                        .foregroundColor(AiRedesignPalette.textSecondary)
                                        .frame(width: 72, alignment: .leading)

                                    Spacer(minLength: 4)

                                    Text(row.delta.map { String(format: "%+.1f", locale: Locale(identifier: "es_ES"), $0) } ?? "—")
                                        .font(.system(size: 14, weight: .bold, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundColor(trendLabelAndColor.1 == AiRedesignPalette.textSecondary ? AiRedesignPalette.textPrimary : trendLabelAndColor.1)

                                    Spacer(minLength: 4)

                                    Text(trendLabelAndColor.0)
                                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                                        .foregroundColor(trendLabelAndColor.1)
                                        .frame(minWidth: 96, alignment: .trailing)
                                }
                                .padding(.horizontal, 13)
                                .padding(.vertical, 11)
                                .background(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .fill(AiRedesignPalette.nestedTile)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7)
                                )
                            }
                        }

                        Text("Basado en medias móviles de 7 días durante cada ventana.")
                            .font(ImprovingFont.caption(11.5))
                            .foregroundColor(AiRedesignPalette.textMuted)
                    }
                    .padding(16)
                }

                // Educational Card
                AiSurfaceCard(cornerRadius: 22) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("¿Qué es el VO2 máximo?")
                            .font(.system(size: 16.5, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                        Text("Mide el volumen máximo de oxígeno que tu cuerpo utiliza durante un esfuerzo intenso. Es un indicador clave de capacidad cardiovascular, resistencia aeróbica y longevidad.")
                            .font(ImprovingFont.body(13.5))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                            .lineSpacing(3)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                }

                FitnessResourceCarousel(items: [
                    FitnessResourceItem(
                        id: "res_vo2",
                        badgeIcon: "lungs.fill",
                        heroTitle: "VO2 máximo",
                        heroSubtitle: "Fundamentos",
                        cardTitle: "Fundamentos: VO2 máximo",
                        cardDescription: "Entiende cómo refleja tu VO2 máximo tu forma física y longevidad.",
                        gradientHexA: 0x3D495C,
                        gradientHexB: 0x57483D,
                        fullGuideBody: "Combinar un 80% de sesiones aeróbicas suaves en Zona 2 con un 20% de intervalos de alta intensidad en Zonas 4–5 es la estrategia con mayor respaldo científico para elevar tu VO2 máximo de forma constante."
                    )
                ])
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 40)
        }
        .background(AiRedesignPalette.canvas.ignoresSafeArea())
    }

    // MARK: - 3C. Recuperación de frecuencia cardíaca (HRR) Detail Sheet

    private var hrRecoveryDetailView: some View {
        let win = windowDates
        let values: [Double?] = win.isos.map { iso in
            guard let day = store.activeHistory[iso] else { return nil }
            if selectedActivityFilter == "Todas" {
                return day.hrRecoveryBpm
            }
            let matching = day.workouts.filter { $0.title == selectedActivityFilter }.compactMap(\.hrRecovery1MinBpm)
            if !matching.isEmpty {
                return matching.reduce(0, +) / Double(matching.count)
            }
            return day.workouts.contains(where: { $0.title == selectedActivityFilter }) ? day.hrRecoveryBpm : nil
        }
        let realVals = values.compactMap { $0 }
        let avgHrr = realVals.isEmpty ? nil : Int((realVals.reduce(0, +) / Double(realVals.count)).rounded())
        let rec = store.latestHrRecoveryRecord
        let eval = rec.map { WhoopPhysiologyEngine.standardizeHrRecovery($0.value, profile: store.userProfile) }

        let insightTitle: String = {
            guard let e = eval else { return "Sin lecturas de HRR" }
            return "HRR en rango \(e.categoryTitle)"
        }()
        let insightShort: String = {
            guard let r = rec else { return "Registra entrenamientos con pulso para calcular tu recuperación." }
            return "Descenso de \(Int(r.value.rounded())) ppm al minuto tras esfuerzo."
        }()
        let insightLong: String = {
            guard let r = rec, let e = eval else {
                return "Tras tus sesiones con Apple Watch, WHOOP o Helio Strap, Improving calcula cuántas pulsaciones baja tu pulso en el primer minuto."
            }
            return "Tu última recuperación de frecuencia cardíaca fue de \(Int(r.value.rounded())) ppm (\(e.categoryTitle))." + (avgHrr.map { " El promedio del período seleccionado se sitúa en \($0) ppm." } ?? "")
        }()

        return ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                standardTopBar(title: "Recuperación de frecuencia cardíaca")

                activityFilterChipsBar

                if store.shouldShowEmbeddedAiMessages {
                    metricInsightBanner(
                        icon: "heart",
                        iconTint: eval?.activeColor ?? DetailSemanticColors.recoveryGreen,
                        iconBg: (eval?.activeColor ?? DetailSemanticColors.recoveryGreen).opacity(AiRedesignPalette.isDark ? 0.18 : 0.14),
                        title: insightTitle,
                        shortText: insightShort,
                        longText: insightLong
                    )
                }

                AiSurfaceCard(cornerRadius: 22) {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(rec.map { "\(Int($0.value.rounded())) ppm" } ?? "Sin datos")
                                    .font(.system(size: rec != nil ? 34 : 24, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundColor(rec != nil ? AiRedesignPalette.textPrimary : AiRedesignPalette.textMuted)
                                Text(rec.map { formatShortDate($0.dateIso) } ?? formatShortDate(store.selectedDateIso))
                                    .font(ImprovingFont.caption(12.5))
                                    .foregroundColor(AiRedesignPalette.textSecondary)
                            }
                            Spacer()
                            if let e = eval {
                                Text(e.categoryTitle)
                                    .font(.system(size: 13, weight: .bold, design: .rounded))
                                    .foregroundColor(e.activeColor)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 5)
                                    .background(Capsule().fill(e.activeColor.opacity(AiRedesignPalette.isDark ? 0.18 : 0.14)))
                            }
                        }

                        HStack {
                            Text(win.rangeTitle)
                                .font(ImprovingFont.caption(12))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                            Spacer()
                            if let avg = avgHrr {
                                Text("Prom. \(avg) ppm")
                                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundColor(AiRedesignPalette.textSecondary)
                            }
                        }

                        Vo2AmberAreaChart(
                            optionalPoints: values,
                            dates: win.shortLabels,
                            lineStartColor: DetailSemanticColors.hrCoral,
                            lineEndColor: DetailSemanticColors.hrCoral,
                            averageBadgeText: avgHrr.map { "Prom. \($0) ppm" },
                            valueFormatter: { "\(Int($0.rounded())) ppm" }
                        )

                        FitnessRangeControlBar(
                            selectedRange: $selectedRange,
                            canStepBackward: true,
                            canStepForward: windowPageOffset > 0,
                            onStepBackward: { windowPageOffset += 1 },
                            onStepForward: { windowPageOffset = max(0, windowPageOffset - 1) },
                            onRangeChanged: { windowPageOffset = 0 }
                        )
                    }
                    .padding(16)
                }

                if let e = eval, let r = rec {
                    FiveSegmentRangeBar(
                        labels: e.labels,
                        activeSegmentIndex: e.activeSegmentIndex,
                        activeColor: e.activeColor,
                        pointerFraction: e.pointerFraction,
                        rangeTitle: e.categoryTitle,
                        subtitle: "Descenso al minuto 1",
                        footerDate: "Último dato: \(formatShortDate(r.dateIso))"
                    )
                }

                AiSurfaceCard(cornerRadius: 22) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("¿Qué es la recuperación de la frecuencia cardíaca?")
                            .font(.system(size: 16.5, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                        Text("Mide cuántas pulsaciones desciende tu corazón durante el primer minuto después de terminar una sesión. Un descenso más rápido refleja mayor tono vagal y adaptación cardiovascular.")
                            .font(ImprovingFont.body(13.5))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                            .lineSpacing(3)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                }

                FitnessResourceCarousel(items: [
                    FitnessResourceItem(
                        id: "res_hrr",
                        badgeIcon: "book.closed.fill",
                        heroTitle: "Recuperación FC",
                        heroSubtitle: "Fundamentos",
                        cardTitle: "Fundamentos: Recuperación de FC",
                        cardDescription: "Entiende cómo se recupera tu corazón tras esfuerzos exigentes.",
                        gradientHexA: 0x3D4C3E,
                        gradientHexB: 0x5A483A,
                        fullGuideBody: "La caída de pulsaciones en el primer minuto tras detener un entrenamiento refleja la reactivación parasimpática del nervio vago. Valores por encima de 30–35 ppm indican una excelente respuesta autónoma."
                    )
                ])
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 40)
        }
        .background(AiRedesignPalette.canvas.ignoresSafeArea())
    }

    // MARK: - 3D. Foco cardiovascular Detail Sheet

    private var cardioFocusDetailView: some View {
        let win = windowDates
        let dailyTriples: [(low: Int, high: Int, anaero: Int)] = win.isos.map { iso in
            guard let day = store.activeHistory[iso] else { return (0, 0, 0) }
            if selectedActivityFilter != "Todas" {
                let ws = day.workouts.filter { $0.title == selectedActivityFilter }
                let z6 = ws.reduce([0, 0, 0, 0, 0, 0]) { acc, w in
                    let arr = w.hrZoneMinutes6
                        ?? w.hrZoneSeconds6.map { $0.map { Int((Double($0) / 60.0).rounded()) } }
                        ?? [0, 0, 0, 0, 0, 0]
                    return (0..<6).map { acc[$0] + ($0 < arr.count ? arr[$0] : 0) }
                }
                return (z6[0] + z6[1] + z6[2], z6[3] + z6[4], z6[5])
            }
            let z0 = day.hrZone0Minutes ?? 0
            let z = day.hrZoneMinutes
            let low = z0 + (z.count > 0 ? z[0] : 0) + (z.count > 1 ? z[1] : 0)
            let high = (z.count > 2 ? z[2] : 0) + (z.count > 3 ? z[3] : 0)
            let an = z.count > 4 ? z[4] : 0
            return (low, high, an)
        }
        let totLow = dailyTriples.reduce(0) { $0 + $1.low }
        let totHigh = dailyTriples.reduce(0) { $0 + $1.high }
        let totAn = dailyTriples.reduce(0) { $0 + $1.anaero }
        let grandTotal = totLow + totHigh + totAn
        let pLow = grandTotal > 0 ? Int((Double(totLow) / Double(grandTotal) * 100.0).rounded()) : 0
        let pHigh = grandTotal > 0 ? Int((Double(totHigh) / Double(grandTotal) * 100.0).rounded()) : 0
        let pAn = grandTotal > 0 ? max(0, 100 - pLow - pHigh) : 0

        let domTitle = grandTotal == 0 ? "Sin datos" : (pLow >= pHigh && pLow >= pAn ? "Aeróbico bajo" : (pHigh >= pAn ? "Aeróbico alto" : "Anaeróbico"))
        let domPct = max(pLow, max(pHigh, pAn))

        let insightTitle = grandTotal == 0 ? "Sin zonas registradas" : (pLow >= 70 ? "Predomina el trabajo suave" : "Buen estímulo intenso")
        let insightShort = grandTotal == 0
            ? "Todavía no hay minutos en zonas cardíacas en este período."
            : "\(pLow) % en zona aeróbica baja durante este período."
        let insightLong = grandTotal == 0
            ? "Todavía no hay minutos en zonas cardíacas en este período."
            : "Un \(pLow) % de tu volumen fue aeróbico bajo (\(totLow) min), \(pHigh) % aeróbico alto (\(totHigh) min) y \(pAn) % anaeróbico (\(totAn) min). Añadir un bloque semanal en Zona 4 ayuda a impulsar tu VO2 máximo."

        let lowColor = AiRedesignPalette.activeGreen
        let highColor = AiRedesignPalette.primaryAccent
        let anColor = DetailSemanticColors.strainWarm

        return ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                standardTopBar(title: "Foco cardiovascular")

                activityFilterChipsBar

                if store.shouldShowEmbeddedAiMessages {
                    metricInsightBanner(
                        icon: "figure.run",
                        iconTint: DetailSemanticColors.recoveryGreen,
                        iconBg: AiRedesignPalette.emeraldPillBg,
                        title: insightTitle,
                        shortText: insightShort,
                        longText: insightLong
                    )
                }

                AiSurfaceCard(cornerRadius: 22) {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(domTitle)
                                    .font(ImprovingFont.caption(13))
                                    .foregroundColor(AiRedesignPalette.textSecondary)
                                Text(grandTotal > 0 ? "\(domPct) %" : "Sin datos")
                                    .font(.system(size: grandTotal > 0 ? 32 : 24, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundColor(grandTotal > 0 ? AiRedesignPalette.textPrimary : AiRedesignPalette.textMuted)
                            }
                            Spacer()
                            Text(win.rangeTitle)
                                .font(ImprovingFont.caption(12))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                        }

                        CardioFocusStackedBarChart(dailyTriples: dailyTriples, dateLabels: win.shortLabels)

                        FitnessRangeControlBar(
                            selectedRange: $selectedRange,
                            canStepBackward: true,
                            canStepForward: windowPageOffset > 0,
                            onStepBackward: { windowPageOffset += 1 },
                            onStepForward: { windowPageOffset = max(0, windowPageOffset - 1) },
                            onRangeChanged: { windowPageOffset = 0 }
                        )
                    }
                    .padding(16)
                }

                // Desglose Card
                AiSurfaceCard(cornerRadius: 22) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Desglose del foco cardiovascular")
                            .font(.system(size: 16.5, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)

                        VStack(spacing: 10) {
                            focusTileRow("Aeróbico bajo", value: totLow, pct: pLow, color: lowColor)
                            focusTileRow("Aeróbico alto", value: totHigh, pct: pHigh, color: highColor)
                            focusTileRow("Anaeróbico", value: totAn, pct: pAn, color: anColor)
                        }
                    }
                    .padding(16)
                }

                // Educational Card
                AiSurfaceCard(cornerRadius: 22) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("¿Qué es el foco cardiovascular?")
                            .font(.system(size: 16.5, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                        Text("Resume cómo se reparte tu tiempo de entrenamiento entre intensidad aeróbica baja, aeróbica alta y anaeróbica para equilibrar base y picos de esfuerzo.")
                            .font(ImprovingFont.body(13.5))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                            .lineSpacing(3)

                        VStack(alignment: .leading, spacing: 8) {
                            zoneExplainBullet(color: lowColor, title: "Aeróbico bajo:", body: "ritmo de conversación sostenido que construye base mitocondrial.")
                            zoneExplainBullet(color: highColor, title: "Aeróbico alto:", body: "esfuerzo moderado-alto sostenido cerca del umbral aeróbico.")
                            zoneExplainBullet(color: anColor, title: "Anaeróbico:", body: "intervalos cortos e intensos o HIIT que elevan tu pico de potencia.")
                        }
                        .padding(.top, 2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                }

                FitnessResourceCarousel(items: [
                    FitnessResourceItem(
                        id: "res_cf",
                        badgeIcon: "book.closed.fill",
                        heroTitle: "Enfoque cardio",
                        heroSubtitle: "Fundamentos",
                        cardTitle: "Fundamentos: Enfoque cardio",
                        cardDescription: "Optimiza tu intensidad de entrenamiento con un esfuerzo aeróbico equilibrado.",
                        gradientHexA: 0x4C5968,
                        gradientHexB: 0x665850,
                        fullGuideBody: "La regla 80/20 en entrenamiento de resistencia consiste en acumular alrededor de un 80% del tiempo en aeróbico bajo para construir mitocondrias y capilares, reservando el 20% para bloques intensos."
                    ),
                    FitnessResourceItem(
                        id: "res_hrz_cf",
                        badgeIcon: "chart.bar.fill",
                        heroTitle: "Zonas de frecuencia cardíaca",
                        heroSubtitle: "Z0 - Z5",
                        cardTitle: "Zonas de frecuencia cardíaca",
                        cardDescription: "Entiende cada zona cardíaca y cuándo entrenar en cada umbral.",
                        gradientHexA: 0x5C3E2E,
                        gradientHexB: 0x262832,
                        fullGuideBody: "Tus 6 zonas se calculan automáticamente con la fórmula de Tanaka y Karvonen a partir de tu edad y tu FC en reposo real."
                    )
                ])
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 40)
        }
        .background(AiRedesignPalette.canvas.ignoresSafeArea())
    }

    private func focusTileRow(_ label: String, value: Int, pct: Int, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(label)
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .foregroundColor(AiRedesignPalette.textPrimary)
                Spacer()
                HStack(spacing: 4) {
                    Text("\(value)")
                        .font(.system(size: 13.5, weight: .medium, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textSecondary)
                    Text("·")
                        .foregroundColor(AiRedesignPalette.textMuted)
                    Text("\(pct) %")
                        .font(.system(size: 13.5, weight: .bold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                }
                .monospacedDigit()
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(AiRedesignPalette.trackFill)
                    if pct > 0 {
                        Capsule()
                            .fill(color)
                            .frame(width: max(8, geo.size.width * CGFloat(min(pct, 100)) / 100.0))
                    } else if value > 0 {
                        Capsule()
                            .fill(color.opacity(0.65))
                            .frame(width: 6)
                    }
                }
            }
            .frame(height: 6)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(AiRedesignPalette.nestedTile)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7)
        )
    }

    // MARK: - 3E. Zonas de frecuencia cardíaca Detail Sheet

    private var hrZonesDetailView: some View {
        let win = windowDates
        let minutes6: [Int] = {
            var sums = [0, 0, 0, 0, 0, 0]
            for iso in win.isos {
                guard let day = store.activeHistory[iso] else { continue }
                if selectedActivityFilter != "Todas" {
                    for w in day.workouts where w.title == selectedActivityFilter {
                        if let z6 = w.hrZoneMinutes6 ?? w.hrZoneSeconds6.map({ $0.map { Int((Double($0) / 60.0).rounded()) } }) {
                            for i in 0..<min(6, z6.count) { sums[i] += z6[i] }
                        }
                    }
                } else {
                    sums[0] += day.hrZone0Minutes ?? 0
                    for i in 0..<min(5, day.hrZoneMinutes.count) {
                        sums[i + 1] += day.hrZoneMinutes[i]
                    }
                }
            }
            return sums
        }()
        let totalM = minutes6.reduce(0, +)
        let dominantIdx = minutes6.enumerated().max(by: { $0.element < $1.element })?.offset ?? 1
        let activeIdx = (selectedZoneIdx >= 0 && selectedZoneIdx < 6) ? selectedZoneIdx : dominantIdx
        let bpmRanges = WhoopPhysiologyEngine.hrZoneRangesBpm(
            profile: store.userProfile,
            restingHrBpm: store.restingHrBpm > 30 ? store.restingHrBpm : nil,
            observedPeakHrBpm: store.observedPeakHrBpm90d
        )
        let activeRange = bpmRanges[min(activeIdx, bpmRanges.count - 1)]
        let activeMins = minutes6[activeIdx]
        let activeDurText = activeMins >= 60 ? "\(activeMins / 60) h \(activeMins % 60) min" : "\(activeMins) min"
        let palette = HrZonesSixBarChart.zoneColors

        let zoneNames = ["Reposo", "Muy suave", "Aeróbico", "Tempo", "Umbral", "Máximo"]
        let zoneDescriptions = [
            "Histórico basal y recuperación pasiva.",
            "Recuperación activa, calentamiento y movilidad suave.",
            "Resistencia aeróbica sostenida y oxidación de grasas.",
            "Esfuerzo moderado que mejora la capacidad cardiovascular.",
            "Alta intensidad para intervalos largos y mejora del umbral.",
            "Esfuerzo máximo para sprints cortos y pico anaeróbico."
        ]

        let insightTitle = totalM == 0 ? "Sin zonas registradas" : (dominantIdx <= 2 ? "Mucho movimiento suave" : "Buena carga cardiovascular")
        let domMins = minutes6[dominantIdx]
        let domText = domMins >= 60 ? "\(domMins / 60) h \(domMins % 60) min" : "\(domMins) min"
        let insightShort = totalM == 0
            ? "Todavía no se acumularon minutos por zonas en este período."
            : "\(domText) en Zona \(dominantIdx) favoreciendo \(dominantIdx <= 2 ? "recuperación" : "adaptación")."
        let insightLong = totalM == 0
            ? "Todavía no se acumularon minutos por zonas en este período."
            : "Tu zona predominante es Zona \(dominantIdx) con \(domText) (\(bpmRanges[dominantIdx].low)–\(bpmRanges[dominantIdx].high) ppm). Total acumulado: \(totalM / 60) h \(totalM % 60) min."

        return ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                standardTopBar(title: "Zonas de frecuencia cardíaca")

                activityFilterChipsBar

                if store.shouldShowEmbeddedAiMessages {
                    metricInsightBanner(
                        icon: "waveform.path.ecg",
                        iconTint: AiRedesignPalette.primaryAccent,
                        iconBg: AiRedesignPalette.bluePillBg,
                        title: insightTitle,
                        shortText: insightShort,
                        longText: insightLong
                    )
                }

                AiSurfaceCard(cornerRadius: 22) {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(alignment: .top) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Zona \(activeIdx)")
                                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                                    .foregroundColor(palette[activeIdx])
                                Text(totalM > 0 ? activeDurText : "Sin datos")
                                    .font(.system(size: totalM > 0 ? 30 : 24, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundColor(totalM > 0 ? AiRedesignPalette.textPrimary : AiRedesignPalette.textMuted)
                            }
                            Spacer()
                            Text("\(activeRange.low)–\(activeRange.high) ppm")
                                .font(.system(size: 12.5, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(AiRedesignPalette.bluePillFg)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Capsule().fill(AiRedesignPalette.bluePillBg))
                        }

                        HrZonesSixBarChart(minutes6: minutes6, selectedZone: $selectedZoneIdx)

                        FitnessRangeControlBar(
                            selectedRange: $selectedRange,
                            canStepBackward: true,
                            canStepForward: windowPageOffset > 0,
                            onStepBackward: { windowPageOffset += 1 },
                            onStepForward: { windowPageOffset = max(0, windowPageOffset - 1) },
                            onRangeChanged: { windowPageOffset = 0 }
                        )
                    }
                    .padding(16)
                }

                // 6-Zone Interactive Breakdown Card
                AiSurfaceCard(cornerRadius: 22) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("¿Qué son las zonas de frecuencia cardíaca?")
                            .font(.system(size: 16.5, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)

                        VStack(spacing: 8) {
                            ForEach(0..<min(6, bpmRanges.count), id: \.self) { i in
                                let isSel = activeIdx == i
                                let rng = bpmRanges[i]
                                let rangeStr: String = {
                                    if i == 0 { return "< \(rng.high + 1) ppm" }
                                    if i == 5 { return "\(rng.low)+ ppm" }
                                    return "\(rng.low)–\(rng.high) ppm"
                                }()
                                Button {
                                    AppHaptics.selection()
                                    selectedZoneIdx = i
                                } label: {
                                    HStack {
                                        Text("Z\(i) · \(zoneNames[i])")
                                            .font(.system(size: 14, weight: isSel ? .bold : .medium, design: .rounded))
                                            .foregroundColor(isSel ? AiRedesignPalette.primaryAccent : AiRedesignPalette.textPrimary)
                                        Spacer()
                                        Text(rangeStr)
                                            .font(.system(size: 13.5, weight: isSel ? .bold : .medium, design: .rounded))
                                            .monospacedDigit()
                                            .foregroundColor(isSel ? AiRedesignPalette.textPrimary : AiRedesignPalette.textSecondary)
                                    }
                                    .padding(.horizontal, 13)
                                    .padding(.vertical, 11)
                                    .background(
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .fill(isSel ? AiRedesignPalette.card : AiRedesignPalette.nestedTile)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                                            .strokeBorder(isSel ? AiRedesignPalette.primaryAccent.opacity(0.45) : AiRedesignPalette.nestedBorder, lineWidth: isSel ? 1.1 : 0.7)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        Text("Zona \(activeIdx) (\(zoneNames[activeIdx])): \(zoneDescriptions[activeIdx])")
                            .font(ImprovingFont.caption(12.5))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                            .padding(.top, 2)
                    }
                    .padding(16)
                }

                FitnessResourceCarousel(items: [
                    FitnessResourceItem(
                        id: "res_hrz",
                        badgeIcon: "chart.bar.fill",
                        heroTitle: "Zonas de frecuencia cardíaca",
                        heroSubtitle: "Z0 - Z5",
                        cardTitle: "Zonas de frecuencia cardíaca",
                        cardDescription: "Aprende a utilizar tus zonas de pulso para planificar cada sesión.",
                        gradientHexA: 0x5B3F30,
                        gradientHexB: 0x262832,
                        fullGuideBody: "Tus zonas se calibran automáticamente con tu FC máxima de Tanaka (208 − 0,7 × edad) y tu FC en reposo real."
                    )
                ])
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 40)
        }
        .background(AiRedesignPalette.canvas.ignoresSafeArea())
    }

    // MARK: - 3F. Todos los músculos (Fuerza Overview)

    private var strengthOverviewView: some View {
        let win = windowDates
        let setsCurByDay = Dictionary(grouping: store.strengthLogs.filter { s in
            guard s.completed else { return false }
            if selectedMuscleDropdown == "Todos los músculos" { return true }
            return s.primaryMuscles.contains(where: { $0.rawValue == selectedMuscleDropdown })
                || s.secondaryMuscles.contains(where: { $0.rawValue == selectedMuscleDropdown })
        }, by: \.dateIso)

        let includeAllMuscles = (selectedMuscleDropdown == "Todos los músculos")
        let dailySetsCur: [Double] = win.isos.map { iso in
            let logged = setsCurByDay[iso]?.count ?? 0
            let wkSets = includeAllMuscles ? (store.activeHistory[iso]?.workouts ?? []).compactMap(\.totalSets).reduce(0, +) : 0
            return Double(max(logged, wkSets))
        }
        let dailySetsPrev: [Double] = win.prevIsos.map { iso in
            let logged = setsCurByDay[iso]?.count ?? 0
            let wkSets = includeAllMuscles ? (store.activeHistory[iso]?.workouts ?? []).compactMap(\.totalSets).reduce(0, +) : 0
            return Double(max(logged, wkSets))
        }
        let dailyVolCur: [Double] = win.isos.map { iso in
            let logged = (setsCurByDay[iso] ?? []).reduce(0.0) { $0 + Double($1.reps) * $1.weightKg }
            let wkVol = includeAllMuscles ? (store.activeHistory[iso]?.workouts ?? []).compactMap(\.totalVolumeKg).reduce(0, +) : 0
            return max(logged, wkVol)
        }
        let dailyVolPrev: [Double] = win.prevIsos.map { iso in
            let logged = (setsCurByDay[iso] ?? []).reduce(0.0) { $0 + Double($1.reps) * $1.weightKg }
            let wkVol = includeAllMuscles ? (store.activeHistory[iso]?.workouts ?? []).compactMap(\.totalVolumeKg).reduce(0, +) : 0
            return max(logged, wkVol)
        }

        let totSetsCur = Int(dailySetsCur.reduce(0, +).rounded())
        let totSetsPrev = Int(dailySetsPrev.reduce(0, +).rounded())
        let totVolCur = Int(dailyVolCur.reduce(0, +).rounded())
        let totVolPrev = Int(dailyVolPrev.reduce(0, +).rounded())
        let muscAnalysis = store.trainingLoadAnalysis(tab: .muscular, spanDays: spanDays, windowPageOffset: windowPageOffset)
        let prevMuscAnalysis = store.trainingLoadAnalysis(tab: .muscular, spanDays: spanDays, windowPageOffset: windowPageOffset + 1)

        let curWorkoutsDated: [(iso: String, workout: EffortEventItem)] = win.isos.flatMap { iso in
            (store.activeHistory[iso]?.workouts ?? [])
                .filter { w in
                    let isStr = w.categoryLabel == "Fuerza" || (w.totalSets ?? 0) > 0 || !(w.loggedExercises ?? []).isEmpty
                    guard isStr else { return false }
                    if includeAllMuscles { return true }
                    if let exs = w.loggedExercises, exs.contains(where: { $0.muscleBreakdown.contains(where: { $0.muscle.rawValue == selectedMuscleDropdown }) }) {
                        return true
                    }
                    if let tms = w.targetMuscles, tms.contains(where: { $0.localizedCaseInsensitiveCompare(selectedMuscleDropdown) == .orderedSame }) {
                        return true
                    }
                    return false
                }
                .map { (iso, $0) }
        }
        let orderedStrengthWorkouts = sortNewestFirst
            ? curWorkoutsDated.sorted { ($0.iso, $0.workout.timeRange) > ($1.iso, $1.workout.timeRange) }
            : curWorkoutsDated.sorted { ($0.iso, $0.workout.timeRange) < ($1.iso, $1.workout.timeRange) }

        let chartCur = selectedStrengthKpi == 1 ? dailyVolCur : (selectedStrengthKpi == 2 ? muscAnalysis.points.map(\.load) : dailySetsCur)
        let chartPrev = selectedStrengthKpi == 1 ? dailyVolPrev : (selectedStrengthKpi == 2 ? prevMuscAnalysis.points.map(\.load) : dailySetsPrev)
        let chartMax: Double = {
            if isBarMode || selectedStrengthKpi == 2 {
                return chartCur.max() ?? 0
            }
            return chartCur.reduce(0, +)
        }()
        let fmt: (Double) -> String = { v in
            if selectedStrengthKpi == 1 {
                return v >= 1000 ? String(format: "%.2fk", locale: Locale(identifier: "es_ES"), v / 1000.0) : "\(Int(v.rounded()))"
            }
            return "\(Int(v.rounded()))"
        }

        let insightTitle = totSetsCur > 0 ? "Fuerza retomada" : "Sin series registradas"
        let insightShort = totSetsCur > 0
            ? "Volumen semanal en ascenso tras tus últimas sesiones."
            : "Registra series en Fitness para seguir tu volumen y carga."
        let insightLong = totSetsCur > 0
            ? "Has completado \(totSetsCur) series y \(totVolCur) kg acumulados en estos \(spanDays) días (carga muscular \(muscAnalysis.currentLoad), estado \(muscAnalysis.currentState.rawValue))."
            : "Registra tus series en Fitness o inicia una rutina anclada para ver aquí el volumen total y la frescura por músculo."

        return ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                // Top Bar
                HStack(spacing: 10) {
                    AiCircleIconButton(systemName: "xmark", size: 38, iconSize: 14, action: onBack)

                    Menu {
                        Button("Todos los músculos") { selectedMuscleDropdown = "Todos los músculos" }
                        ForEach(MuscleGroupKind.allCases) { m in
                            Button(m.rawValue) { selectedMuscleDropdown = m.rawValue }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Text(selectedMuscleDropdown)
                                .font(.system(size: 17, weight: .bold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.textPrimary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                            Image(systemName: "chevron.down")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                        }
                    }

                    Spacer(minLength: 4)

                    Button {
                        AppHaptics.selection()
                        currentRoute = .muscleGroups
                    } label: {
                        Text("Mapa muscular")
                            .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Capsule().fill(AiRedesignPalette.card).shadow(color: AiRedesignPalette.cardShadow, radius: 6, y: 2))
                            .overlay(Capsule().strokeBorder(AiRedesignPalette.cardBorder, lineWidth: 0.85))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 8)

                if store.shouldShowEmbeddedAiMessages {
                    metricInsightBanner(
                        icon: "dumbbell.fill",
                        iconTint: DetailSemanticColors.strainWarm,
                        iconBg: AiRedesignPalette.amberPillBg,
                        title: insightTitle,
                        shortText: insightShort,
                        longText: insightLong
                    )
                }

                // Chart + KPIs Card
                AiSurfaceCard(cornerRadius: 22) {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 10) {
                            strengthKpiTile(
                                idx: 0, title: "Total series",
                                value: "\(totSetsCur)",
                                sub: "\(totSetsCur >= totSetsPrev ? "+" : "−")\(abs(totSetsCur - totSetsPrev))"
                            )
                            strengthKpiTile(
                                idx: 1, title: "Volumen total",
                                value: "\(totVolCur) kg",
                                sub: "\(totVolCur >= totVolPrev ? "+" : "−")\(abs(totVolCur - totVolPrev)) kg"
                            )
                        }

                        HStack {
                            Text(win.rangeTitle)
                                .font(ImprovingFont.caption(12))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                            Spacer()
                            Button {
                                AppHaptics.selection()
                                selectedStrengthKpi = (selectedStrengthKpi == 2) ? 1 : 2
                            } label: {
                                Text(selectedStrengthKpi == 2 ? "Carga \(muscAnalysis.currentLoad) · \(muscAnalysis.currentState.rawValue)" : "Máx. \(fmt(chartMax))\(selectedStrengthKpi == 1 ? " kg" : "")")
                                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundColor(AiRedesignPalette.textSecondary)
                            }
                            .buttonStyle(.plain)
                        }

                        ActivityComparisonBarOrLineChart(
                            dailyCurrent: chartCur,
                            dailyPrevious: chartPrev,
                            dateLabels: win.shortLabels,
                            isBarMode: isBarMode,
                            accentStart: DetailSemanticColors.strainWarm,
                            accentEnd: DetailSemanticColors.strainWarm,
                            valueFormatter: fmt,
                            height: 152,
                            isCumulativeInLineMode: selectedStrengthKpi != 2
                        )

                        FitnessRangeControlBar(
                            selectedRange: $selectedRange,
                            canStepBackward: true,
                            canStepForward: windowPageOffset > 0,
                            onStepBackward: { windowPageOffset += 1 },
                            onStepForward: { windowPageOffset = max(0, windowPageOffset - 1) },
                            onRangeChanged: { windowPageOffset = 0 }
                        )
                    }
                    .padding(16)
                }

                // Historial de actividad Card
                AiSurfaceCard(cornerRadius: 22) {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("Historial de actividad")
                                .font(.system(size: 16.5, weight: .bold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.textPrimary)
                            Spacer()
                            Button {
                                AppHaptics.selection()
                                sortNewestFirst.toggle()
                            } label: {
                                Image(systemName: "arrow.up.arrow.down")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(AiRedesignPalette.textSecondary)
                                    .frame(width: 30, height: 30)
                                    .background(Circle().fill(AiRedesignPalette.nestedTile))
                            }
                            .buttonStyle(.plain)
                        }

                        if orderedStrengthWorkouts.isEmpty {
                            Text("No hay sesiones de fuerza registradas en este período.")
                                .font(ImprovingFont.body(13.5))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                                .padding(.vertical, 6)
                        } else {
                            VStack(spacing: 10) {
                                ForEach(orderedStrengthWorkouts, id: \.workout.id) { entry in
                                    let w = entry.workout
                                    let st = WorkoutSportStyle.resolve(title: w.title, category: w.categoryLabel)
                                    let setsCount = w.totalSets ?? (w.loggedExercises?.reduce(0) { $0 + $1.sets.count } ?? 0)
                                    let volKg = Int((w.totalVolumeKg ?? (w.loggedExercises?.reduce(0.0) { $0 + $1.totalVolumeKg } ?? 0)).rounded())
                                    Button {
                                        AppHaptics.selection()
                                        onOpenWorkout?(w)
                                    } label: {
                                        HStack(spacing: 12) {
                                            ZStack {
                                                Circle()
                                                    .fill(st.fg.opacity(AiRedesignPalette.isDark ? 0.16 : 0.12))
                                                    .frame(width: 38, height: 38)
                                                Image(systemName: st.icon)
                                                    .font(.system(size: 15, weight: .semibold))
                                                    .foregroundColor(st.fg)
                                            }

                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(w.title)
                                                    .font(.system(size: 14.5, weight: .semibold, design: .rounded))
                                                    .foregroundColor(AiRedesignPalette.textPrimary)
                                                    .lineLimit(1)
                                                Text(setsCount > 0 ? "\(formatShortDate(entry.iso)) · \(setsCount) series" : "\(formatShortDate(entry.iso)) · \(w.durationMin) min")
                                                    .font(ImprovingFont.caption(12))
                                                    .foregroundColor(AiRedesignPalette.textSecondary)
                                            }

                                            Spacer(minLength: 6)

                                            Text(volKg > 0 ? "\(volKg) kg" : "\(w.kcal) kcal")
                                                .font(.system(size: 14.5, weight: .bold, design: .rounded))
                                                .monospacedDigit()
                                                .foregroundColor(AiRedesignPalette.textPrimary)
                                        }
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 11)
                                        .background(
                                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                                .fill(AiRedesignPalette.nestedTile)
                                        )
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 16, style: .continuous)
                                                .strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7)
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    .padding(16)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 40)
        }
        .background(AiRedesignPalette.canvas.ignoresSafeArea())
    }

    private func strengthKpiTile(idx: Int, title: String, value: String, sub: String) -> some View {
        let active = selectedStrengthKpi == idx
        return Button {
            AppHaptics.selection()
            selectedStrengthKpi = idx
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(ImprovingFont.caption(12))
                    .foregroundColor(AiRedesignPalette.textSecondary)
                Text(value)
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(AiRedesignPalette.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(13)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(active ? AiRedesignPalette.card : AiRedesignPalette.nestedTile)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(active ? DetailSemanticColors.strainWarm.opacity(0.60) : AiRedesignPalette.nestedBorder, lineWidth: active ? 1.2 : 0.7)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - 3G. Grupos musculares Detail Sheet

    private var muscleGroupsDetailView: some View {
        let cal = Calendar.current
        let targetDate = cal.date(byAdding: .day, value: -muscleDateOffset, to: store.selectedDate) ?? store.selectedDate
        let snapshots = store.muscleGroupSnapshots(for: targetDate)

        let compactDateText: String = {
            let fmt = AppFormatters.weekdayDayMonthEs
            let raw = fmt.string(from: targetDate).replacingOccurrences(of: ".", with: "")
            return raw.prefix(1).uppercased() + raw.dropFirst()
        }()

        let filtered: [MuscleGroupSnapshot] = {
            var list = snapshots
            if let f = muscleStateFilter {
                list = list.filter { $0.state == f }
            }
            if selectedMuscleDropdown != "Todos los músculos" {
                list = list.filter { $0.muscle.rawValue == selectedMuscleDropdown }
            }
            let rank: (MuscleFreshnessState) -> Int = { st in
                switch st {
                case .recovered: return 0
                case .fatigued: return 1
                case .exhausted: return 2
                case .calibrating: return 3
                }
            }
            return list.sorted { a, b in
                switch muscleModeTab {
                case 0:
                    if a.recentVolumeKg != b.recentVolumeKg {
                        return sortNewestFirst ? (a.recentVolumeKg > b.recentVolumeKg) : (a.recentVolumeKg < b.recentVolumeKg)
                    }
                    return sortNewestFirst ? (a.recentSets > b.recentSets) : (a.recentSets < b.recentSets)
                case 1:
                    if a.loadScore != b.loadScore {
                        return sortNewestFirst ? (a.loadScore > b.loadScore) : (a.loadScore < b.loadScore)
                    }
                    return a.freshnessPct < b.freshnessPct
                default:
                    if sortNewestFirst {
                        if rank(a.state) != rank(b.state) { return rank(a.state) < rank(b.state) }
                        return a.freshnessPct > b.freshnessPct
                    } else {
                        if rank(a.state) != rank(b.state) { return rank(a.state) > rank(b.state) }
                        return a.freshnessPct < b.freshnessPct
                    }
                }
            }
        }()

        let recCnt = snapshots.filter { $0.state == .recovered }.count
        let fatList = snapshots.filter { $0.state == .fatigued || $0.state == .exhausted }
        let fatCnt = fatList.count
        let insightTitle = fatCnt > 0 ? "Músculos listos y otros aún fatigados" : (recCnt > 0 ? "Grupos musculares recuperados" : "Calibrando grupos musculares")
        let insightShort: String = {
            if fatCnt > 0 {
                let names = fatList.prefix(2).map(\.muscle.rawValue).joined(separator: " y ")
                return "\(recCnt) grupos al 100 %; \(names.lowercased()) en recuperación."
            }
            return recCnt > 0 ? "Todos tus grupos musculares listos para entrenar." : "Registra sesiones de fuerza para estimar la frescura muscular."
        }()
        let insightLong: String = {
            if fatCnt > 0 {
                return "Tienes \(recCnt) grupos recuperados en verde y \(fatCnt) aún fatigados tras tus sesiones recientes. Prioriza los grupos frescos si entrenas hoy y deja 48 h a los fatigados."
            }
            return "Registra sesiones de fuerza o sincroniza tus entrenamientos de Apple Health para seguir la recuperación individual de los 20 grupos musculares."
        }()

        return ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                // Top Bar (`‹ | Grupos musculares | ‹ Mié, 23 dic ›`)
                HStack(spacing: 8) {
                    AiCircleIconButton(systemName: "chevron.left", size: 38, iconSize: 14, action: onBack)

                    Spacer(minLength: 4)

                    Text("Grupos musculares")
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    HStack(spacing: 4) {
                        Button {
                            AppHaptics.selection()
                            muscleDateOffset += 1
                        } label: {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                                .frame(width: 18, height: 26)
                        }
                        .buttonStyle(.plain)

                        Button {
                            AppHaptics.selection()
                            muscleDateOffset = 0
                        } label: {
                            Text(compactDateText)
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.textPrimary)
                                .lineLimit(1)
                        }
                        .buttonStyle(.plain)

                        Button {
                            AppHaptics.selection()
                            muscleDateOffset = max(0, muscleDateOffset - 1)
                        } label: {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundColor(muscleDateOffset > 0 ? AiRedesignPalette.textSecondary : AiRedesignPalette.textMuted.opacity(0.3))
                                .frame(width: 18, height: 26)
                        }
                        .buttonStyle(.plain)
                        .disabled(muscleDateOffset == 0)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(AiRedesignPalette.card).shadow(color: AiRedesignPalette.cardShadow, radius: 6, y: 2))
                    .overlay(Capsule().strokeBorder(AiRedesignPalette.cardBorder, lineWidth: 0.85))
                }
                .padding(.top, 8)

                // 3-Segment Mode Bar (Volumen total | Carga muscular | Frescura muscular)
                HStack(spacing: 4) {
                    muscleSegmentTab("Volumen total", idx: 0)
                    muscleSegmentTab("Carga muscular", idx: 1)
                    muscleSegmentTab("Frescura muscular", idx: 2)
                }
                .padding(4)
                .background(Capsule().fill(AiRedesignPalette.card))
                .overlay(Capsule().strokeBorder(AiRedesignPalette.cardBorder, lineWidth: 0.8))

                if store.shouldShowEmbeddedAiMessages {
                    metricInsightBanner(
                        icon: "figure.stand",
                        iconTint: DetailSemanticColors.recoveryGreen,
                        iconBg: AiRedesignPalette.emeraldPillBg,
                        title: insightTitle,
                        shortText: insightShort,
                        longText: insightLong
                    )
                }

                // Dual Anatomical Boxes (Frontal | Posterior) + Filter Chips
                AiSurfaceCard(cornerRadius: 22) {
                    VStack(spacing: 14) {
                        AnatomicalMuscleMapCanvas(
                            snapshots: snapshots,
                            filterState: muscleStateFilter,
                            compact: false,
                            showPanelBoxes: true
                        )

                        HStack(spacing: 6) {
                            muscleFilterChip(title: "Todo", tint: AiRedesignPalette.textPrimary, active: muscleStateFilter == nil) {
                                muscleStateFilter = nil
                            }
                            muscleFilterChip(title: "Recuperado", tint: DetailSemanticColors.recoveryGreen, active: muscleStateFilter == .recovered) {
                                muscleStateFilter = .recovered
                            }
                            muscleFilterChip(title: "Fatigado", tint: DetailSemanticColors.strainWarm, active: muscleStateFilter == .fatigued) {
                                muscleStateFilter = .fatigued
                            }
                            muscleFilterChip(title: "Agotado", tint: DetailSemanticColors.hrCoral, active: muscleStateFilter == .exhausted) {
                                muscleStateFilter = .exhausted
                            }
                        }
                    }
                    .padding(16)
                }

                // 20-Muscle List Card
                AiSurfaceCard(cornerRadius: 22) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Menu {
                                Button("Todos los músculos") { selectedMuscleDropdown = "Todos los músculos" }
                                ForEach(MuscleGroupKind.allCases) { m in
                                    Button(m.rawValue) { selectedMuscleDropdown = m.rawValue }
                                }
                            } label: {
                                HStack(spacing: 5) {
                                    Text(selectedMuscleDropdown)
                                        .font(.system(size: 14.5, weight: .bold, design: .rounded))
                                        .foregroundColor(AiRedesignPalette.textPrimary)
                                    Image(systemName: "chevron.down")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundColor(AiRedesignPalette.textSecondary)
                                }
                            }
                            Spacer()
                            Button {
                                AppHaptics.selection()
                                sortNewestFirst.toggle()
                            } label: {
                                Image(systemName: "arrow.up.arrow.down")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(AiRedesignPalette.textSecondary)
                                    .frame(width: 30, height: 30)
                                    .background(Circle().fill(AiRedesignPalette.nestedTile))
                            }
                            .buttonStyle(.plain)
                        }

                        VStack(spacing: 8) {
                            ForEach(filtered) { snap in
                                let stColor = semanticMuscleColor(snap.state)
                                HStack(spacing: 10) {
                                    Text(snap.muscle.rawValue)
                                        .font(.system(size: 14.5, weight: .semibold, design: .rounded))
                                        .foregroundColor(AiRedesignPalette.textPrimary)
                                    Spacer()
                                    if muscleModeTab == 0 {
                                        Text("\(snap.recentSets) ser · \(Int(snap.recentVolumeKg.rounded())) kg")
                                            .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                                            .monospacedDigit()
                                            .foregroundColor(AiRedesignPalette.textSecondary)
                                    } else if muscleModeTab == 1 {
                                        Text("Carga \(snap.loadScore)")
                                            .font(.system(size: 13.5, weight: .bold, design: .rounded))
                                            .monospacedDigit()
                                            .foregroundColor(stColor)
                                    } else {
                                        Text(snap.state == .calibrating ? "Calibrando" : "\(snap.freshnessPct) %")
                                            .font(.system(size: 14, weight: .bold, design: .rounded))
                                            .monospacedDigit()
                                            .foregroundColor(stColor)
                                    }
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 12)
                                .background(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .fill(AiRedesignPalette.nestedTile)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7)
                                )
                            }
                        }
                    }
                    .padding(16)
                }

                FitnessResourceCarousel(items: [
                    FitnessResourceItem(
                        id: "res_mg_load",
                        badgeIcon: "scope",
                        heroTitle: "Carga muscular",
                        heroSubtitle: "Fundamentos",
                        cardTitle: "Fundamentos: Carga muscular",
                        cardDescription: "Entrena con propósito comprendiendo tu carga muscular.",
                        gradientHexA: 0x4E3F37,
                        gradientHexB: 0x242730,
                        fullGuideBody: "Tu carga muscular refleja el estrés mecánico acumulado en los últimos 7 y 28 días por grupo muscular."
                    ),
                    FitnessResourceItem(
                        id: "res_mg_fresh",
                        badgeIcon: "bolt.batteryblock.fill",
                        heroTitle: "Frescura muscular",
                        heroSubtitle: "Fundamentos",
                        cardTitle: "Fundamentos: Frescura muscular",
                        cardDescription: "Sabe cuándo apretar y cuándo dar descanso a cada músculo.",
                        gradientHexA: 0x4A4035,
                        gradientHexB: 0x22262E,
                        fullGuideBody: "Cada grupo muscular se recupera en 48–72 horas según la intensidad. Entrenar músculos recuperados en verde reduce el riesgo de lesión."
                    )
                ])
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 40)
        }
        .background(AiRedesignPalette.canvas.ignoresSafeArea())
    }

    // MARK: - Shared Nordic / OLED Helpers

    private func standardTopBar(title: String) -> some View {
        ZStack {
            Text(title)
                .font(.system(size: 17, weight: .bold, design: .rounded))
                .foregroundColor(AiRedesignPalette.textPrimary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .padding(.horizontal, 48)

            HStack {
                AiCircleIconButton(systemName: "xmark", size: 38, iconSize: 14, action: onBack)
                Spacer()
            }
        }
        .padding(.top, 8)
    }

    private func metricInsightBanner(
        icon: String,
        iconTint: Color,
        iconBg: Color,
        title: String,
        shortText: String,
        longText: String
    ) -> some View {
        Button {
            AppHaptics.selection()
            withAnimation(.spring(response: 0.30, dampingFraction: 0.84)) {
                insightExpanded.toggle()
            }
        } label: {
            AiSurfaceCard(cornerRadius: 20) {
                HStack(alignment: insightExpanded ? .top : .center, spacing: 12) {
                    ZStack {
                        Circle()
                            .fill(iconBg)
                            .frame(width: 36, height: 36)
                        Image(systemName: icon)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(iconTint)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text(title)
                            .font(.system(size: 14.5, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                            .multilineTextAlignment(.leading)
                        Text(insightExpanded ? longText : shortText)
                            .font(ImprovingFont.caption(12.5))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                            .multilineTextAlignment(.leading)
                            .lineLimit(insightExpanded ? nil : 2)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Spacer(minLength: 4)

                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(AiRedesignPalette.textMuted)
                        .rotationEffect(.degrees(insightExpanded ? 90 : 0))
                        .padding(.top, insightExpanded ? 4 : 0)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 13)
            }
        }
        .buttonStyle(.plain)
    }

    private var barLineToggleControl: some View {
        HStack(spacing: 2) {
            Button {
                AppHaptics.selection()
                isBarMode = true
            } label: {
                Image(systemName: "chart.bar.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(isBarMode ? AiRedesignPalette.textPrimary : AiRedesignPalette.textMuted)
                    .frame(width: 34, height: 28)
                    .background(Capsule().fill(isBarMode ? AiRedesignPalette.card : .clear))
            }
            .buttonStyle(.plain)

            Button {
                AppHaptics.selection()
                isBarMode = false
            } label: {
                Image(systemName: "chart.xyaxis.line")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(!isBarMode ? AiRedesignPalette.textPrimary : AiRedesignPalette.textMuted)
                    .frame(width: 34, height: 28)
                    .background(Capsule().fill(!isBarMode ? AiRedesignPalette.card : .clear))
            }
            .buttonStyle(.plain)
        }
        .padding(3)
        .background(Capsule().fill(AiRedesignPalette.nestedTile))
        .overlay(Capsule().strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))
    }

    private var activityFilterChipsBar: some View {
        VStack(spacing: 8) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    let filteredNames = activitySearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? availableActivityNames
                        : availableActivityNames.filter { $0.localizedCaseInsensitiveContains(activitySearchQuery) || $0 == "Todas" }

                    ForEach(filteredNames, id: \.self) { name in
                        let active = selectedActivityFilter == name
                        Button {
                            AppHaptics.selection()
                            selectedActivityFilter = name
                        } label: {
                            Text(name)
                                .font(.system(size: 12.5, weight: active ? .bold : .medium, design: .rounded))
                                .foregroundColor(active ? AiRedesignPalette.textPrimary : AiRedesignPalette.textSecondary)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8)
                                .background(
                                    Capsule()
                                        .fill(active ? AiRedesignPalette.card : AiRedesignPalette.nestedTile)
                                        .shadow(color: active ? AiRedesignPalette.cardShadow : .clear, radius: 4, y: 1)
                                )
                                .overlay(
                                    Capsule()
                                        .strokeBorder(active ? AiRedesignPalette.cardBorder : AiRedesignPalette.nestedBorder, lineWidth: 0.8)
                                )
                        }
                        .buttonStyle(.plain)
                    }

                    if availableActivityNames.count > 4 {
                        Button {
                            AppHaptics.selection()
                            withAnimation(.easeInOut(duration: 0.2)) {
                                showActivitySearch.toggle()
                                if !showActivitySearch { activitySearchQuery = "" }
                            }
                        } label: {
                            Image(systemName: showActivitySearch ? "xmark" : "magnifyingglass")
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundColor(showActivitySearch ? AiRedesignPalette.primaryAccentOnSolid : AiRedesignPalette.textSecondary)
                                .frame(width: 34, height: 34)
                                .background(Circle().fill(showActivitySearch ? AiRedesignPalette.primaryAccent : AiRedesignPalette.nestedTile))
                                .overlay(Circle().strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Filtrar actividades por nombre")
                    }
                }
            }

            if showActivitySearch {
                TextField("Buscar deporte o actividad…", text: $activitySearchQuery)
                    .font(ImprovingFont.body(14))
                    .foregroundColor(AiRedesignPalette.textPrimary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(AiRedesignPalette.card))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(AiRedesignPalette.cardBorder, lineWidth: 0.8))
            }
        }
    }

    private func muscleSegmentTab(_ title: String, idx: Int) -> some View {
        let active = muscleModeTab == idx
        return Button {
            AppHaptics.selection()
            muscleModeTab = idx
        } label: {
            Text(title)
                .font(.system(size: 12, weight: active ? .bold : .medium, design: .rounded))
                .foregroundColor(active ? AiRedesignPalette.textPrimary : AiRedesignPalette.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.82)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .padding(.horizontal, 6)
                .background(
                    Capsule()
                        .fill(active ? AiRedesignPalette.nestedTile : .clear)
                )
                .overlay(
                    Capsule()
                        .strokeBorder(active ? AiRedesignPalette.cardBorder : .clear, lineWidth: 0.8)
                )
        }
        .buttonStyle(.plain)
    }

    private func muscleFilterChip(title: String, tint: Color, active: Bool, action: @escaping () -> Void) -> some View {
        Button {
            AppHaptics.selection()
            action()
        } label: {
            Text(title)
                .font(.system(size: 12, weight: active ? .bold : .semibold, design: .rounded))
                .foregroundColor(active ? (title == "Todo" ? AiRedesignPalette.textPrimary : tint) : tint.opacity(0.85))
                .lineLimit(1)
                .minimumScaleFactor(0.82)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 7)
                .padding(.horizontal, 6)
                .background(
                    Capsule()
                        .fill(active ? AiRedesignPalette.card : AiRedesignPalette.nestedTile)
                        .shadow(color: active ? AiRedesignPalette.cardShadow : .clear, radius: 4, y: 1)
                )
                .overlay(
                    Capsule()
                        .strokeBorder(active ? tint.opacity(0.45) : AiRedesignPalette.nestedBorder, lineWidth: active ? 1.0 : 0.7)
                )
        }
        .buttonStyle(.plain)
    }

    private func zoneExplainBullet(color: Color, title: String, body: String) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Circle().fill(color).frame(width: 7, height: 7).padding(.top, 5.5)
            (Text(title).fontWeight(.semibold).foregroundColor(AiRedesignPalette.textPrimary) + Text(" \(body)").foregroundColor(AiRedesignPalette.textSecondary))
                .font(ImprovingFont.caption(13))
                .lineSpacing(2.5)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
