import SwiftUI
import MapKit
import CoreLocation
import WatchKit

// MARK: - 1. Effort Detail View (Photos 007..010)

struct WatchEffortDetailView: View {
    @EnvironmentObject var store: WatchStore
    @EnvironmentObject var liveHr: WatchLiveHRMonitor

    var body: some View {
        let snap = (store.snapshot?.isStale() == true) ? nil : store.snapshot
        let strain = snap?.strainPct
        let totalDurMin = snap?.totalActiveDurationMin ?? (snap?.activities ?? []).reduce(0) { $0 + $1.durationMin }
        let snapKcal = snap?.totalBurnedKcal ?? 0
        let totalKcal = snapKcal > 0 ? snapKcal : (liveHr.todayActiveKcal ?? 0)
        let activities = snap?.activities ?? []
        let zones6 = snap?.hrZoneMinutes6 ?? [0, 0, 0, 0, 0, 0]

        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Spacer()
                    WatchLargeDetailRingView(
                        value: strain,
                        ringColors: [WatchPalette.strainYellow, WatchPalette.strainAmber, WatchPalette.strainCoral],
                        innerTint: WatchPalette.strainAmber,
                        targetLowPct: snap?.optimalStrainLowPct,
                        targetHighPct: snap?.optimalStrainHighPct
                    )
                    Spacer()
                }
                .padding(.vertical, 4)

                VStack(alignment: .leading, spacing: 2) {
                    Text("\(totalDurMin) min")
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(.white)
                    Text("Duración")
                        .font(.system(size: 13.5, weight: .medium, design: .rounded))
                        .foregroundColor(WatchPalette.textSecondary)
                }

                Divider().opacity(0.25)

                VStack(alignment: .leading, spacing: 2) {
                    Text("\(totalKcal) kcal")
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(.white)
                    Text("Energía")
                        .font(.system(size: 13.5, weight: .medium, design: .rounded))
                        .foregroundColor(WatchPalette.textSecondary)
                }

                Text("\(activities.count) \(activities.count == 1 ? "actividad" : "actividades")")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundColor(WatchPalette.textMuted)
                    .padding(.top, 4)

                if activities.isEmpty {
                    Text("Tus entrenamientos de hoy aparecerán aquí al sincronizar.")
                        .font(.system(size: 11.5, design: .rounded))
                        .foregroundColor(WatchPalette.textSecondary)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.06)))
                } else {
                    ForEach(activities) { act in
                        NavigationLink {
                            WatchActivityDetailView(activityId: act.id, fallback: act)
                        } label: {
                            activitySummaryCard(act)
                                .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }

                Divider().opacity(0.25)
                    .padding(.top, 4)

                VStack(alignment: .leading, spacing: 8) {
                    Text("Zonas de FC")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundColor(WatchPalette.textSecondary)

                    WatchHRZoneBarsView(zoneMinutes6: zones6)
                }

                NavigationLink {
                    WatchWorkoutLauncherView()
                } label: {
                    Label("Iniciar entrenamiento", systemImage: "plus.circle.fill")
                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                        .foregroundColor(WatchPalette.strainAmber)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(WatchPalette.strainAmber.opacity(0.18)))
                        .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
                .padding(.top, 4)
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 14)
        }
        .navigationTitle("Esfuerzo")
        .containerBackground(
            LinearGradient(
                colors: [WatchPalette.effortBgTop, WatchPalette.effortBgBottom],
                startPoint: .top,
                endPoint: .bottom
            ),
            for: .navigation
        )
    }

    private func activitySummaryCard(_ act: WatchActivitySummary) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                Text(act.title)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                    .lineLimit(2)
                Text(act.timeRange)
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(WatchPalette.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
            .background(Color.white.opacity(0.11))

            HStack {
                Text("Esfuerzo")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundColor(WatchPalette.textSecondary)
                Spacer()
                Text("\(act.strainPct)%")
                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(.white)
                WatchMiniActivityRing(
                    pct: act.strainPct,
                    colors: [WatchPalette.strainYellow, WatchPalette.strainAmber, WatchPalette.strainCoral]
                )
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .background(Color.black.opacity(0.32))
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

// MARK: - 2. Individual Activity Detail View (Photos 011..020)

struct WatchActivityDetailView: View {
    @EnvironmentObject var store: WatchStore
    let activityId: String
    let fallback: WatchActivitySummary

    @State private var pageIndex: Int = 0
    @State private var showRpeEditor: Bool = false

    private var activity: WatchActivitySummary {
        store.snapshot?.activities?.first(where: { $0.id == activityId }) ?? fallback
    }

    var body: some View {
        let act = activity

        TabView(selection: $pageIndex) {
            // Page 0: Summary, Map, Duration, Distance, Speed, Energy, Elevation, HR, Source (Photos 011..015)
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(act.title)
                            .font(.system(size: 18, weight: .bold, design: .rounded))
                            .foregroundColor(.white)
                        Text(act.dateTimeLabel)
                            .font(.system(size: 13, weight: .medium, design: .rounded))
                            .foregroundColor(WatchPalette.textSecondary)
                    }

                    HStack {
                        Text("Esfuerzo")
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .foregroundColor(.white)
                        Spacer()
                        Text("\(act.strainPct)%")
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(.white)
                        WatchMiniActivityRing(
                            pct: act.strainPct,
                            colors: [WatchPalette.strainYellow, WatchPalette.strainAmber, WatchPalette.strainCoral]
                        )
                    }
                    .padding(.vertical, 2)

                    Divider().opacity(0.25)

                    if let loc = act.locationName, !loc.isEmpty {
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: "location.fill")
                                .font(.system(size: 12))
                                .foregroundColor(WatchPalette.textSecondary)
                                .padding(.top, 3)
                            Text(loc)
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                                .foregroundColor(.white)
                        }
                    }

                    if act.routeCoords.count >= 2 {
                        WatchActivityRouteMapView(coords: act.routeCoords)
                    }

                    metricRow(icon: nil, label: "Duración total", value: WatchPalette.formatHMS(act.totalDurationSec ?? (act.durationMin * 60)))
                    metricRow(icon: nil, label: "Tiempo actividad", value: WatchPalette.formatHMS(act.activeDurationSec ?? (act.durationMin * 60)))

                    if let dist = act.distanceKm, dist > 0.01 {
                        metricRow(
                            icon: "mappin.and.ellipse",
                            label: "Distancia",
                            value: String(format: "%.2f km", locale: Locale(identifier: "es_ES"), dist)
                        )
                    }
                    if let spd = act.avgSpeedKmh, spd > 0.1 {
                        metricRow(
                            icon: "stopwatch.fill",
                            label: "Velocidad",
                            value: String(format: "%.1f km/h", locale: Locale(identifier: "es_ES"), spd)
                        )
                    }

                    metricRow(icon: "flame.fill", label: "Energía total", value: "\(act.kcal) kcal")

                    if let elev = act.elevationM, elev > 0.5 {
                        metricRow(icon: "triangle.fill", label: "Desnivel", value: "\(Int(elev.rounded())) m")
                    }

                    if act.avgHrBpm > 0 {
                        metricRow(icon: "heart.fill", label: "Frecuencia cardíaca", value: "\(act.avgHrBpm) ppm")
                    }

                    Divider().opacity(0.25)

                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "applewatch")
                            .font(.system(size: 12))
                            .foregroundColor(WatchPalette.textSecondary)
                            .padding(.top, 2)
                        Text("Rastreado con\n\(act.sourceName ?? "Apple Watch")")
                            .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                            .foregroundColor(WatchPalette.textSecondary)
                    }
                    .padding(.top, 2)
                }
                .padding(.horizontal, 6)
                .padding(.bottom, 14)
            }
            .tag(0)

            // Page 1: RPE, HR Curve + Zones, HR Recovery (Photos 016..019)
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    // Perceived Effort (interactive RPE editor synced to iPhone!)
                    Button {
                        WKInterfaceDevice.current().play(.click)
                        showRpeEditor = true
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Esfuerzo percibido")
                                    .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                                    .foregroundColor(WatchPalette.textSecondary)
                                Text(act.rpe.map { WatchPalette.rpeDescription($0) } ?? "Toca para puntuar")
                                    .font(.system(size: 15.5, weight: .bold, design: .rounded))
                                    .foregroundColor(.white)
                            }
                            Spacer()
                            rpeRingBadge(rpe: act.rpe)
                        }
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Color.white.opacity(0.08)))
                        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).stroke(Color.white.opacity(0.14), lineWidth: 0.7))
                        .contentShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    Divider().opacity(0.25)

                    // HR Zones + Curve
                    let domZone = dominantZoneIndex(act.hrZoneSeconds6)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Zonas de FC")
                            .font(.system(size: 14.5, weight: .bold, design: .rounded))
                            .foregroundColor(.white)

                        HStack(alignment: .firstTextBaseline) {
                            Text(act.avgHrBpm > 0 ? "\(act.avgHrBpm) ppm" : "— ppm")
                                .font(.system(size: 16.5, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(.white)
                            Spacer()
                            Text("Zona \(domZone)")
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                                .foregroundColor(WatchPalette.hrZoneColor(domZone))
                        }

                        if act.hrCurvePoints.count >= 2 {
                            WatchWorkoutHrCurveView(
                                points: act.hrCurvePoints,
                                zoneColor: WatchPalette.hrZoneColor(domZone),
                                timeRange: act.timeRange
                            )
                        }

                        let zoneMin6 = (act.hrZoneSeconds6 ?? [0, 0, 0, 0, 0, 0]).map { Int((Double($0) / 60.0).rounded()) }
                        WatchHRZoneBarsView(zoneMinutes6: zoneMin6)
                            .padding(.top, 4)
                    }

                    Divider().opacity(0.25)

                    // Heart Rate Recovery (Photo 019)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Recuperación de frecuencia cardíaca")
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .foregroundColor(.white)
                        Text(act.hrRecovery1MinBpm.map { "\(Int($0.rounded())) ppm" } ?? "— ppm")
                            .font(.system(size: 18, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(act.hrRecovery1MinBpm == nil ? WatchPalette.textSecondary : WatchPalette.recoveryGreen)
                        if act.hrRecovery1MinBpm == nil {
                            Text("Los datos de RFC requieren llegar a la Zona 4")
                                .font(.system(size: 12.5, weight: .medium, design: .rounded))
                                .foregroundColor(WatchPalette.textMuted)
                                .padding(.top, 2)
                        }
                    }
                }
                .padding(.horizontal, 6)
                .padding(.bottom, 14)
            }
            .tag(1)

            // Page 2: Splits (/km) (Photo 020)
            if !act.splits.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Splits (/km)")
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                            .foregroundColor(.white)

                        let pacesSec: [Int] = act.splits.map { Self.parsePaceSeconds($0.paceText) ?? max($0.durationSec, 1) }
                        let maxSec = max(pacesSec.max() ?? 1, 1)
                        let minSec = max(pacesSec.min() ?? 1, 1)
                        let span = max(Double(maxSec - minSec), 1.0)

                        ForEach(Array(act.splits.enumerated()), id: \.element.id) { idx, sp in
                            let spPace = pacesSec[idx]
                            let frac = maxSec == minSec
                                ? 0.65
                                : (0.28 + 0.72 * (Double(spPace - minSec) / span))
                            HStack(spacing: 8) {
                                Text(sp.label)
                                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundColor(WatchPalette.textSecondary)
                                    .frame(width: 28, alignment: .leading)

                                GeometryReader { geo in
                                    Capsule()
                                        .fill(Color.white)
                                        .frame(width: max(geo.size.width * CGFloat(frac), 12), height: 6)
                                        .frame(maxHeight: .infinity, alignment: .center)
                                }
                                .frame(height: 14)

                                Text(sp.paceText)
                                    .font(.system(size: 15, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundColor(.white)
                                    .frame(minWidth: 40, alignment: .trailing)
                            }
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.bottom, 14)
                }
                .tag(2)
            }
        }
        .tabViewStyle(.verticalPage)
        .containerBackground(
            LinearGradient(
                colors: [WatchPalette.effortBgTop, WatchPalette.effortBgBottom],
                startPoint: .top,
                endPoint: .bottom
            ),
            for: .navigation
        )
        .sheet(isPresented: $showRpeEditor) {
            WatchRpePickerSheet(initialRpe: act.rpe ?? 6) { newRpe in
                store.updateWorkoutRpe(workoutId: act.id, newRpe: newRpe)
            }
        }
    }

    private func metricRow(icon: String?, label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                if let ic = icon {
                    Image(systemName: ic)
                        .font(.system(size: 11.5))
                        .foregroundColor(WatchPalette.textSecondary)
                }
                Text(label)
                    .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                    .foregroundColor(WatchPalette.textSecondary)
            }
            Text(value)
                .font(.system(size: 19, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundColor(.white)
        }
    }

    private func rpeRingBadge(rpe: Int?) -> some View {
        let val = rpe ?? 0
        let frac = min(max(Double(val) / 10.0, 0), 1)
        return ZStack {
            Circle()
                .stroke(Color.white.opacity(0.14), lineWidth: 3.5)
            Circle()
                .trim(from: 0, to: frac)
                .stroke(
                    LinearGradient(
                        colors: [WatchPalette.sleepPeriwinkle, WatchPalette.strainYellow, WatchPalette.strainAmber],
                        startPoint: .bottomLeading,
                        endPoint: .topTrailing
                    ),
                    style: StrokeStyle(lineWidth: 3.5, lineCap: .round)
                )
                .rotationEffect(.degrees(140))
            Text(rpe.map { "\($0)" } ?? "—")
                .font(.system(size: 13, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundColor(WatchPalette.strainAmber)
        }
        .frame(width: 30, height: 30)
    }

    private func dominantZoneIndex(_ sec6: [Int]?) -> Int {
        guard let arr = sec6, !arr.isEmpty else { return 1 }
        var bestIdx = 1
        var bestVal = -1
        for (i, v) in arr.enumerated() where v > bestVal {
            bestVal = v
            bestIdx = i
        }
        return bestIdx
    }

    private static func parsePaceSeconds(_ paceText: String) -> Int? {
        let digitsAndColon = paceText.filter { $0.isNumber || $0 == ":" }
        let parts = digitsAndColon.split(separator: ":")
        guard parts.count == 2, let mins = Int(parts[0]), let secs = Int(parts[1]), mins >= 0, secs >= 0 else {
            return nil
        }
        let total = mins * 60 + secs
        return total > 0 ? total : nil
    }
}

private struct WatchActivityRouteMapView: View {
    let coords: [WatchRouteCoord]
    @State private var cameraPosition: MapCameraPosition

    init(coords: [WatchRouteCoord]) {
        self.coords = coords
        let lats = coords.map(\.lat)
        let lons = coords.map(\.lon)
        let minLat = lats.min() ?? 0
        let maxLat = lats.max() ?? 0
        let minLon = lons.min() ?? 0
        let maxLon = lons.max() ?? 0
        let region = MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2.0, longitude: (minLon + maxLon) / 2.0),
            span: MKCoordinateSpan(
                latitudeDelta: max((maxLat - minLat) * 1.45, 0.004),
                longitudeDelta: max((maxLon - minLon) * 1.45, 0.004)
            )
        )
        _cameraPosition = State(initialValue: .region(region))
    }

    var body: some View {
        let clCoords = coords.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }

        Map(position: $cameraPosition, interactionModes: []) {
            MapPolyline(coordinates: clCoords)
                .stroke(Color(red: 0.16, green: 0.56, blue: 1.0), lineWidth: 3.5)

            if let first = clCoords.first {
                Annotation("", coordinate: first) {
                    Circle()
                        .fill(Color.black)
                        .frame(width: 10, height: 10)
                        .overlay(Circle().stroke(Color.white, lineWidth: 2.5))
                }
            }
            if let last = clCoords.last {
                Annotation("", coordinate: last) {
                    Image(systemName: "flag.circle.fill")
                        .font(.system(size: 13))
                        .foregroundColor(.white)
                        .background(Circle().fill(Color.black))
                }
            }
        }
        .frame(height: 82)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .allowsHitTesting(false)
    }
}

private struct WatchWorkoutHrCurveView: View {
    let points: [WatchSeriesPoint]
    let zoneColor: Color
    let timeRange: String

    var body: some View {
        let parts = timeRange.components(separatedBy: " - ")
        let startLbl = parts.first ?? ""
        let endLbl = parts.count > 1 ? parts[1] : ""
        let midLbl: String = {
            if let f = points.first, let l = points.last {
                let mid = (f.minuteOfDay + l.minuteOfDay) / 2
                return String(format: "%02d:%02d", (mid / 60) % 24, mid % 60)
            }
            return ""
        }()

        VStack(spacing: 4) {
            Canvas { ctx, size in
                guard points.count >= 2 else { return }
                let vals = points.map(\.value)
                let minV = max((vals.min() ?? 60) - 8, 40)
                let maxV = max((vals.max() ?? 140) + 8, minV + 15)
                let span = max(maxV - minV, 10)
                let w = size.width
                let h = size.height

                // Horizontal reference grid lines
                for yFrac in [0.05, 0.5, 0.95] {
                    var g = Path()
                    g.move(to: CGPoint(x: 0, y: h * yFrac))
                    g.addLine(to: CGPoint(x: w, y: h * yFrac))
                    ctx.stroke(g, with: .color(Color.white.opacity(0.10)), lineWidth: 0.7)
                }

                var line = Path()
                var area = Path()
                for (i, pt) in points.enumerated() {
                    let x = w * CGFloat(i) / CGFloat(max(points.count - 1, 1))
                    let y = h * CGFloat(1.0 - (pt.value - minV) / span)
                    let cg = CGPoint(x: x, y: y)
                    if i == 0 {
                        line.move(to: cg)
                        area.move(to: CGPoint(x: x, y: h))
                        area.addLine(to: cg)
                    } else {
                        line.addLine(to: cg)
                        area.addLine(to: cg)
                    }
                }
                area.addLine(to: CGPoint(x: w, y: h))
                area.closeSubpath()

                ctx.fill(
                    area,
                    with: .linearGradient(
                        Gradient(colors: [zoneColor.opacity(0.32), Color.clear]),
                        startPoint: CGPoint(x: 0, y: 0),
                        endPoint: CGPoint(x: 0, y: h)
                    )
                )
                ctx.stroke(line, with: .color(zoneColor), style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
            }
            .frame(height: 62)

            HStack {
                Text(startLbl)
                Spacer()
                Text(midLbl)
                Spacer()
                Text(endLbl)
            }
            .font(.system(size: 9.5, weight: .medium, design: .rounded))
            .monospacedDigit()
            .foregroundColor(WatchPalette.textMuted)
        }
    }
}

private struct WatchRpePickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var rpe: Int
    let onSave: (Int) -> Void

    init(initialRpe: Int, onSave: @escaping (Int) -> Void) {
        self._rpe = State(initialValue: min(max(initialRpe, 1), 10))
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 8) {
                HStack(spacing: 10) {
                    Button("-") {
                        WKInterfaceDevice.current().play(.click)
                        rpe = max(1, rpe - 1)
                    }
                    .buttonStyle(.bordered)
                    .frame(width: 40)

                    VStack(spacing: 1) {
                        Text("\(rpe)/10")
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(WatchPalette.strainAmber)
                        Text(WatchPalette.rpeDescription(rpe))
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundColor(WatchPalette.textSecondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)

                    Button("+") {
                        WKInterfaceDevice.current().play(.click)
                        rpe = min(10, rpe + 1)
                    }
                    .buttonStyle(.bordered)
                    .frame(width: 40)
                }

                Button("Guardar") {
                    WKInterfaceDevice.current().play(.success)
                    onSave(rpe)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .tint(WatchPalette.strainAmber)
            }
            .padding(.horizontal, 6)
            .navigationTitle("RPE")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

// MARK: - 3. Recovery Detail View (Photos 021..022)

struct WatchRecoveryDetailView: View {
    @EnvironmentObject var store: WatchStore
    @EnvironmentObject var liveHr: WatchLiveHRMonitor

    var body: some View {
        let snap = (store.snapshot?.isStale() == true) ? nil : store.snapshot
        let rec = snap?.recoveryPct
        let hrv = snap?.hrvMs ?? liveHr.latestHrvMs
        let rhr = snap?.restingHrBpm ?? liveHr.latestRestingHrBpm
        let sd = snap?.sleepDetail
        let sleepPct = snap?.sleepPct ?? 0
        let activityCount = (sd != nil ? 1 : 0) + (sd?.naps.count ?? 0)

        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Spacer()
                    WatchLargeDetailRingView(
                        value: rec,
                        ringColors: WatchPalette.recoveryRingColors(for: rec),
                        innerTint: WatchPalette.recoveryGreen
                    )
                    Spacer()
                }
                .padding(.vertical, 4)

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(hrv.map { String(format: "%.1f ms", locale: Locale(identifier: "es_ES"), $0) } ?? "— ms")
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(.white)
                        HStack(spacing: 4) {
                            Text(snap?.hrvSourceShortLabel.map { "VFC · \($0)" } ?? "VFC")
                                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                .foregroundColor(WatchPalette.textSecondary)
                                .lineLimit(1)
                            if let locked = snap?.isMorningLockFinal {
                                Image(systemName: locked ? "lock.fill" : "clock.arrow.circlepath")
                                    .font(.system(size: 9.5, weight: .bold))
                                    .foregroundColor(locked ? WatchPalette.recoveryGreen : WatchPalette.strainAmber)
                            }
                        }
                    }
                    Spacer()
                    if snap?.hrvDeltaDirection == "up" {
                        WatchStatusTriangleBadge(isUp: true, color: WatchPalette.recoveryGreen)
                    } else if snap?.hrvDeltaDirection == "down" {
                        WatchStatusTriangleBadge(isUp: false, color: WatchPalette.strainAmber)
                    }
                }

                Divider().opacity(0.25)

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(rhr.map { String(format: "%.1f ppm", locale: Locale(identifier: "es_ES"), $0) } ?? "— ppm")
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(.white)
                        Text("FCR")
                            .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                            .foregroundColor(WatchPalette.textSecondary)
                    }
                    Spacer()
                    if snap?.rhrAboveNormal == true {
                        WatchStatusTriangleBadge(isUp: true, color: WatchPalette.strainAmber)
                    }
                }

                Text("\(activityCount) \(activityCount == 1 ? "actividad" : "actividades")")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundColor(WatchPalette.textMuted)
                    .padding(.top, 4)

                if let detail = sd {
                    NavigationLink {
                        WatchPrimarySleepDetailView(detail: detail)
                    } label: {
                        sleepActivityCard(title: "Sueño principal", timeRange: detail.timeRangeLabel, sleepPct: sleepPct)
                            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    ForEach(detail.naps) { nap in
                        napCard(nap)
                    }
                }
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 14)
        }
        .navigationTitle("Recuperación")
        .containerBackground(
            LinearGradient(
                colors: [WatchPalette.recoveryBgTop, Color(red: 0.03, green: 0.07, blue: 0.04)],
                startPoint: .top,
                endPoint: .bottom
            ),
            for: .navigation
        )
    }

    private func sleepActivityCard(title: String, timeRange: String, sleepPct: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                Text(timeRange)
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(WatchPalette.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
            .background(Color.white.opacity(0.11))

            HStack {
                Text("Sueño")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundColor(WatchPalette.textSecondary)
                Spacer()
                Text("\(sleepPct)%")
                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(.white)
                WatchMiniActivityRing(
                    pct: sleepPct,
                    colors: [WatchPalette.sleepPeriwinkle, WatchPalette.sleepIndigo]
                )
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 7)
            .background(Color.black.opacity(0.32))
        }
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func napCard(_ nap: WatchNapItem) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(nap.title)
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .foregroundColor(.white)
            Text(nap.timeRange)
                .font(.system(size: 13, weight: .medium, design: .rounded))
                .monospacedDigit()
                .foregroundColor(WatchPalette.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.10)))
    }
}

// MARK: - 4. Sleep Detail View & Primary Sleep Hypnogram (Photos 023..029)

struct WatchSleepDetailView: View {
    @EnvironmentObject var store: WatchStore

    var body: some View {
        let snap = (store.snapshot?.isStale() == true) ? nil : store.snapshot
        let slpPct = snap?.sleepPct
        let sd = snap?.sleepDetail
        let totalCount = (sd != nil ? 1 : 0) + (sd?.naps.count ?? 0)

        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Spacer()
                    WatchLargeDetailRingView(
                        value: slpPct,
                        ringColors: [WatchPalette.sleepPeriwinkle, WatchPalette.sleepIndigo],
                        innerTint: WatchPalette.sleepIndigo
                    )
                    Spacer()
                }
                .padding(.vertical, 4)

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(sd.map { WatchPalette.formatHoursMinutes($0.inBedMinutes) } ?? "—")
                            .font(.system(size: 21, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(.white)
                        Text("Tiempo en la cama")
                            .font(.system(size: 13.5, weight: .medium, design: .rounded))
                            .foregroundColor(WatchPalette.textSecondary)
                    }
                    Spacer()
                    if sd?.inBedAboveNormal == true {
                        WatchStatusTriangleBadge(isUp: true, color: WatchPalette.hydrationBlue)
                    }
                }

                Divider().opacity(0.25)

                VStack(alignment: .leading, spacing: 2) {
                    let cleanDuration: String = {
                        if let detail = sd { return WatchPalette.formatHoursMinutes(detail.asleepMinutes) }
                        if let txt = snap?.sleepDurationText, txt != "--", !txt.isEmpty { return txt }
                        return "—"
                    }()
                    Text(cleanDuration)
                        .font(.system(size: 21, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(.white)
                    Text("Duración del sueño")
                        .font(.system(size: 13.5, weight: .medium, design: .rounded))
                        .foregroundColor(WatchPalette.textSecondary)
                }

                if let detail = sd {
                    Text("\(totalCount) \(totalCount == 1 ? "actividad" : "actividades")")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundColor(WatchPalette.textMuted)
                        .padding(.top, 4)

                    NavigationLink {
                        WatchPrimarySleepDetailView(detail: detail)
                    } label: {
                        VStack(alignment: .leading, spacing: 0) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Sueño principal")
                                    .font(.system(size: 15, weight: .bold, design: .rounded))
                                    .foregroundColor(.white)
                                Text(detail.timeRangeLabel)
                                    .font(.system(size: 13, weight: .medium, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundColor(WatchPalette.textSecondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 9)
                            .background(Color.white.opacity(0.11))

                            HStack {
                                Text("Sueño")
                                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                                    .foregroundColor(WatchPalette.textSecondary)
                                Spacer()
                                Text("\(slpPct ?? 0)%")
                                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundColor(.white)
                                WatchMiniActivityRing(
                                    pct: slpPct ?? 0,
                                    colors: [WatchPalette.sleepPeriwinkle, WatchPalette.sleepIndigo]
                                )
                            }
                            .padding(.horizontal, 11)
                            .padding(.vertical, 7)
                            .background(Color.black.opacity(0.32))
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    ForEach(detail.naps) { nap in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(nap.title)
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                                .foregroundColor(.white)
                            Text(nap.timeRange)
                                .font(.system(size: 13, weight: .medium, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(WatchPalette.textSecondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 9)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.10)))
                    }
                }
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 14)
        }
        .navigationTitle("Sueño")
        .containerBackground(
            LinearGradient(
                colors: [WatchPalette.sleepBgTop, Color(red: 0.04, green: 0.05, blue: 0.11)],
                startPoint: .top,
                endPoint: .bottom
            ),
            for: .navigation
        )
    }
}

struct WatchPrimarySleepDetailView: View {
    let detail: WatchSleepDetail

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if !detail.stages.isEmpty {
                    WatchSleepHypnogramView(stages: detail.stages)
                        .padding(.top, 2)
                } else {
                    sleepProportionBar(detail)
                        .padding(.top, 2)
                }

                Text(detail.dateRangeLabel)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundColor(WatchPalette.textSecondary)

                VStack(spacing: 7) {
                    stageRow(color: WatchPalette.sleepAwakeOrange, label: "Vigilia", minutes: detail.awakeMinutes)
                    stageRow(color: WatchPalette.sleepPeriwinkle, label: "MOR", minutes: detail.remMinutes)
                    stageRow(color: WatchPalette.sleepIndigo, label: "Central", minutes: detail.coreMinutes)
                    stageRow(color: WatchPalette.sleepDeepPurple, label: "Profundo", minutes: detail.deepMinutes)
                }

                Divider().opacity(0.25)

                ForEach(detail.ratings) { row in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(row.title)
                            .font(.system(size: 13.5, weight: .bold, design: .rounded))
                            .foregroundColor(.white)
                        Text(row.valueLabel)
                            .font(.system(size: 17, weight: .bold, design: .rounded))
                            .foregroundColor(WatchPalette.sleepToneColor(row.tone))
                    }
                    if row.id != detail.ratings.last?.id {
                        Divider().opacity(0.18)
                    }
                }
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 14)
        }
        .navigationTitle("Sueño principal")
        .containerBackground(
            LinearGradient(
                colors: [WatchPalette.sleepBgTop, Color(red: 0.04, green: 0.05, blue: 0.11)],
                startPoint: .top,
                endPoint: .bottom
            ),
            for: .navigation
        )
    }

    private func stageRow(color: Color, label: String, minutes: Int) -> some View {
        HStack {
            HStack(spacing: 6) {
                Circle().fill(color).frame(width: 7, height: 7)
                Text(label)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
            }
            Spacer()
            Text(WatchPalette.formatHoursMinutes(minutes))
                .font(.system(size: 14.5, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundColor(WatchPalette.textSecondary)
        }
    }

    private func sleepProportionBar(_ d: WatchSleepDetail) -> some View {
        let total = max(d.awakeMinutes + d.remMinutes + d.coreMinutes + d.deepMinutes, 1)
        let parts: [(Color, Int)] = [
            (WatchPalette.sleepDeepPurple, d.deepMinutes),
            (WatchPalette.sleepIndigo, d.coreMinutes),
            (WatchPalette.sleepPeriwinkle, d.remMinutes),
            (WatchPalette.sleepAwakeOrange, d.awakeMinutes)
        ]
        return GeometryReader { geo in
            HStack(spacing: 2) {
                ForEach(Array(parts.enumerated()), id: \.offset) { _, part in
                    if part.1 > 0 {
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(part.0)
                            .frame(width: max(geo.size.width * CGFloat(Double(part.1) / Double(total)) - 2, 4))
                    }
                }
            }
        }
        .frame(height: 12)
    }
}

// MARK: - 5. Cardio Load Detail View (Photos 040..041)

struct WatchCardioLoadDetailView: View {
    @EnvironmentObject var store: WatchStore

    var body: some View {
        let snap = (store.snapshot?.isStale() == true) ? nil : store.snapshot
        let cardio = snap?.cardioLoad

        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(cardio.map { "\($0.currentLoad)" } ?? "—")
                        .font(.system(size: 32, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(.white)
                    Text(cardio?.stateTitle ?? "Calibrando")
                        .font(.system(size: 14.5, weight: .semibold, design: .rounded))
                        .foregroundColor(WatchPalette.textSecondary)
                }

                if let c = cardio, !c.points.isEmpty {
                    WatchCardioLoadChartView(
                        points: c.points,
                        optLow: c.optLowSeries,
                        optHigh: c.optHighSeries,
                        showNodes: true,
                        height: 76
                    )

                    WatchIntervalPill(
                        rangeText: "\(c.optimalLow)-\(c.optimalHigh)",
                        bandColor: WatchPalette.cardioLavender
                    )

                    if !c.states.isEmpty {
                        VStack(spacing: 9) {
                            ForEach(c.states) { st in
                                HStack(alignment: .firstTextBaseline, spacing: 7) {
                                    Circle()
                                        .fill(WatchPalette.cardioStateColor(st.colorKey))
                                        .frame(width: 7.5, height: 7.5)
                                    Text(st.title)
                                        .font(.system(size: 14, weight: .bold, design: .rounded))
                                        .foregroundColor(.white)
                                        .fixedSize(horizontal: false, vertical: true)
                                    Spacer(minLength: 4)
                                    Text("\(st.percent)%")
                                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundColor(WatchPalette.textSecondary)
                                }
                            }
                        }
                        .padding(.top, 4)
                    }
                } else {
                    Text("Sincroniza entrenamientos en iPhone para calcular tu carga cardíaca y rango óptimo.")
                        .font(.system(size: 12, design: .rounded))
                        .foregroundColor(WatchPalette.textSecondary)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.06)))
                }
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 14)
        }
        .navigationTitle("Carga cardíaca")
        .containerBackground(
            LinearGradient(
                colors: [WatchPalette.cardioBgTop, Color(red: 0.05, green: 0.04, blue: 0.11)],
                startPoint: .top,
                endPoint: .bottom
            ),
            for: .navigation
        )
    }
}
