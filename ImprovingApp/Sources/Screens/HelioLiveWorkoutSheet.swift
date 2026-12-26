import SwiftUI
import CoreLocation

/// Sport preset for live workouts recorded directly on iPhone powered by Amazfit Helio Strap / WHOOP BLE HR.
enum HelioLiveSportType: String, CaseIterable, Identifiable {
    case running = "Correr"
    case cycling = "Ciclismo"
    case strength = "Fuerza"
    case hiit = "HIIT"
    case walking = "Caminata"
    case functional = "Funcional"
    case rowing = "Remo"
    case other = "Cardio libre"

    var id: String { rawValue }

    var sfSymbol: String {
        switch self {
        case .running: return "figure.run"
        case .cycling: return "figure.outdoor.cycle"
        case .strength: return "dumbbell.fill"
        case .hiit: return "flame.fill"
        case .walking: return "figure.walk"
        case .functional: return "figure.cross.training"
        case .rowing: return "figure.rower"
        case .other: return "heart.circle.fill"
        }
    }

    var categoryLabel: String {
        switch self {
        case .strength, .functional: return "Fuerza"
        default: return "Cardio"
        }
    }

    var supportsOutdoorGps: Bool {
        switch self {
        case .running, .cycling, .walking: return true
        default: return false
        }
    }
}

/// Lightweight foreground CoreLocation distance + route collector for outdoor Helio live workouts.
@MainActor
final class HelioLiveGpsTracker: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private(set) var distanceMeters: Double = 0.0
    private(set) var elevationGainMeters: Double = 0.0
    private(set) var routePoints: [WorkoutRoutePoint] = []
    private var lastLocation: CLLocation? = nil
    private var isTracking: Bool = false

    override init() {
        super.init()
        manager.delegate = self
        manager.activityType = .fitness
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = 5.0
    }

    func start() {
        distanceMeters = 0
        elevationGainMeters = 0
        routePoints = []
        lastLocation = nil
        isTracking = true
        let status = manager.authorizationStatus
        if status == .notDetermined {
            manager.requestWhenInUseAuthorization()
        } else if status == .authorizedWhenInUse || status == .authorizedAlways {
            manager.startUpdatingLocation()
        }
    }

    func stop() {
        isTracking = false
        manager.stopUpdatingLocation()
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let st = manager.authorizationStatus
        Task { @MainActor [weak self] in
            guard let self, self.isTracking else { return }
            if st == .authorizedWhenInUse || st == .authorizedAlways {
                self.manager.startUpdatingLocation()
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor [weak self] in
            guard let self, self.isTracking else { return }
            for loc in locations {
                guard loc.horizontalAccuracy >= 0 && loc.horizontalAccuracy <= 35.0 else { continue }
                if let prev = self.lastLocation {
                    let step = loc.distance(from: prev)
                    if step >= 1.5 && step <= 120.0 {
                        self.distanceMeters += step
                        let altDiff = loc.altitude - prev.altitude
                        if altDiff > 0.5 && altDiff < 30.0 {
                            self.elevationGainMeters += altDiff
                        }
                    }
                }
                self.lastLocation = loc
                let ep = Int64(loc.timestamp.timeIntervalSince1970)
                if self.routePoints.last.map({ ep - $0.epochSec >= 3 }) ?? true {
                    self.routePoints.append(WorkoutRoutePoint(
                        latitude: loc.coordinate.latitude,
                        longitude: loc.coordinate.longitude,
                        altitudeM: loc.verticalAccuracy >= 0 ? loc.altitude : nil,
                        speedMps: loc.speed >= 0 ? loc.speed : nil,
                        epochSec: ep
                    ))
                }
            }
        }
    }
}

/// Live Workout Recorder powered by Amazfit Helio Strap (or WHOOP) live BLE heart rate + optional outdoor GPS.
/// Saves a complete `EffortEventItem` with 6 Karvonen zones, sex-calibrated Banister Strain, Keytel kcal,
/// GPS route/distance, and peak-anchored Heart Rate Recovery directly into `ImprovingStore` (and Apple Health if enabled).
struct HelioLiveWorkoutSheet: View {
    @Environment(\.dismiss) private var dismiss
    var store: ImprovingStore
    var helioTelemetry: HelioLiveTelemetryState
    var whoopTelemetry: LiveBleTelemetryState

    @State private var selectedSport: HelioLiveSportType = .running
    @State private var enableGps: Bool = true
    @State private var isRunning: Bool = false
    @State private var isPaused: Bool = false
    @State private var startDate: Date? = nil
    @State private var elapsedSec: Int = 0
    @State private var hrSamples: [(epoch: Int64, bpm: Int)] = []
    @State private var zoneSeconds6: [Int] = [0, 0, 0, 0, 0, 0]
    @State private var tickerTask: Task<Void, Never>? = nil
    @State private var gpsTracker = HelioLiveGpsTracker()
    @State private var savedConfirmation: String? = nil

    private var currentLiveHr: Int? {
        helioTelemetry.liveHrBpm ?? whoopTelemetry.liveHrBpm
    }

    private var activeSourceLabel: String {
        helioTelemetry.liveHrBpm != nil ? "Amazfit Helio Strap" : (whoopTelemetry.liveHrBpm != nil ? "WHOOP BLE" : "Amazfit Helio Strap")
    }

    var body: some View {
        let norms = WhoopPhysiologyEngine.computePersonalizedNorms(profile: store.userProfile, observedPeakHrBpm: store.observedPeakHrBpm90d)
        let rhr = store.restingHrBpm > 30 ? store.restingHrBpm : norms.restingHrExpected
        let maxHr = Double(max(norms.maxHrBpm, 150))
        let liveZone = currentLiveHr.map { DualSensorFusionEngine.karvonenZoneIndex(bpm: Double($0), rhrRef: rhr, maxHr: maxHr) } ?? 0
        let avgHr = hrSamples.isEmpty ? (currentLiveHr ?? 0) : Int((Double(hrSamples.map(\.bpm).reduce(0, +)) / Double(hrSamples.count)).rounded())
        let estKcal = (elapsedSec >= 30 && avgHr >= 50)
            ? DualSensorFusionEngine.estimateKeytelKcal(avgHr: Double(avgHr), durationMin: Double(elapsedSec) / 60.0, profile: store.userProfile)
            : 0
        let liveStrain = (elapsedSec >= 30 && avgHr >= 50)
            ? WhoopPhysiologyEngine.computeWorkoutStrain(
                durationMin: max(elapsedSec / 60, 1),
                kcal: estKcal,
                avgHrBpm: avgHr,
                rhrBpm: rhr,
                maxHrBpm: maxHr,
                banisterB: store.userProfile.sex.banisterB,
                hrZoneSeconds6: zoneSeconds6
            )
            : (strain21: 0.0, strainPct: 0)

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let done = savedConfirmation {
                        VStack(spacing: 12) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 46))
                                .foregroundColor(BevelColors.emeraldEnd)
                            Text("Entrenamiento guardado")
                                .font(ImprovingFont.sectionTitle(18))
                                .foregroundColor(BevelColors.textPrimary)
                            Text(done)
                                .font(ImprovingFont.caption(12.5))
                                .foregroundColor(BevelColors.textSecondary)
                                .multilineTextAlignment(.center)
                            Button {
                                dismiss()
                            } label: {
                                Text("Listo")
                                    .font(ImprovingFont.caption(13.5))
                                    .fontWeight(.bold)
                                    .foregroundColor(.white)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(Capsule().fill(BevelColors.emeraldEnd))
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(20)
                        .frame(maxWidth: .infinity)
                        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(BevelColors.card))
                    } else {
                        // Live HR + Timer Hero Card
                        VStack(spacing: 10) {
                            HStack {
                                Label(activeSourceLabel, systemImage: "waveform.path.ecg")
                                    .font(ImprovingFont.microLabel(9.5))
                                    .foregroundColor(BevelColors.skyBlue)
                                Spacer()
                                Text(zoneName(liveZone))
                                    .font(ImprovingFont.microLabel(9.5))
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Capsule().fill(zoneColor(liveZone)))
                            }

                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text(currentLiveHr.map { "\($0)" } ?? "--")
                                    .font(.system(size: 56, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundColor(isRunning ? zoneColor(liveZone) : BevelColors.textPrimary)
                                Text("ppm")
                                    .font(ImprovingFont.caption(14))
                                    .foregroundColor(BevelColors.textSecondary)
                            }

                            Text(formatElapsed(elapsedSec))
                                .font(.system(size: 26, weight: .bold, design: .monospaced))
                                .foregroundColor(BevelColors.textPrimary)

                            HStack(spacing: 10) {
                                liveStatBox(title: "ESFUERZO", value: String(format: "%.1f", liveStrain.strain21), tint: BevelColors.amberStart)
                                liveStatBox(title: "KCAL", value: "\(estKcal)", tint: BevelColors.coralHigh)
                                liveStatBox(title: "MEDIA", value: avgHr > 0 ? "\(avgHr) ppm" : "--", tint: BevelColors.skyBlue)
                                if selectedSport.supportsOutdoorGps && enableGps {
                                    liveStatBox(title: "DIST.", value: String(format: "%.2f km", gpsTracker.distanceMeters / 1000.0), tint: BevelColors.emeraldEnd)
                                }
                            }
                        }
                        .padding(16)
                        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(BevelColors.card))
                        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder((isRunning ? zoneColor(liveZone) : BevelColors.cardBorder).opacity(0.5), lineWidth: 1))

                        if !isRunning {
                            // Sport Picker
                            VStack(alignment: .leading, spacing: 8) {
                                Text("ELIGE DISCIPLINA")
                                    .font(ImprovingFont.microLabel(9.5))
                                    .foregroundColor(BevelColors.textMuted)
                                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                                    ForEach(HelioLiveSportType.allCases) { sport in
                                        let sel = selectedSport == sport
                                        Button {
                                            AppHaptics.selection()
                                            selectedSport = sport
                                        } label: {
                                            HStack(spacing: 7) {
                                                Image(systemName: sport.sfSymbol)
                                                    .font(.system(size: 13, weight: .semibold))
                                                Text(sport.rawValue)
                                                    .font(ImprovingFont.caption(12.5))
                                                    .fontWeight(.semibold)
                                                    .lineLimit(1)
                                                Spacer()
                                            }
                                            .foregroundColor(sel ? .white : BevelColors.textPrimary)
                                            .padding(.horizontal, 11)
                                            .padding(.vertical, 9)
                                            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(sel ? BevelColors.emeraldEnd : BevelColors.cardSubtle))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                if selectedSport.supportsOutdoorGps {
                                    Toggle(isOn: $enableGps) {
                                        Text("Registrar ruta y distancia con GPS del iPhone")
                                            .font(ImprovingFont.caption(12))
                                            .foregroundColor(BevelColors.textPrimary)
                                    }
                                    .tint(BevelColors.emeraldEnd)
                                    .padding(.top, 4)
                                }
                            }
                            .padding(14)
                            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(BevelColors.card))
                        } else {
                            // Live 6-Zone Breakdown
                            VStack(alignment: .leading, spacing: 6) {
                                Text("TIEMPO POR ZONA KARVONEN")
                                    .font(ImprovingFont.microLabel(9.5))
                                    .foregroundColor(BevelColors.textMuted)
                                let totalZ = max(zoneSeconds6.reduce(0, +), 1)
                                ForEach(1..<6, id: \.self) { z in
                                    let sec = zoneSeconds6[z]
                                    let frac = Double(sec) / Double(totalZ)
                                    HStack(spacing: 8) {
                                        Text("Z\(z)")
                                            .font(ImprovingFont.caption(11))
                                            .fontWeight(.bold)
                                            .foregroundColor(zoneColor(z))
                                            .frame(width: 22, alignment: .leading)
                                        GeometryReader { geo in
                                            ZStack(alignment: .leading) {
                                                Capsule().fill(BevelColors.cardSubtle)
                                                Capsule().fill(zoneColor(z)).frame(width: max(geo.size.width * frac, sec > 0 ? 4 : 0))
                                            }
                                        }
                                        .frame(height: 8)
                                        Text(formatElapsed(sec))
                                            .font(.system(size: 11, design: .monospaced))
                                            .foregroundColor(BevelColors.textSecondary)
                                            .frame(width: 46, alignment: .trailing)
                                    }
                                }
                            }
                            .padding(14)
                            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(BevelColors.card))
                        }

                        // Action Controls
                        if !isRunning {
                            Button {
                                AppHaptics.mediumImpact()
                                startWorkout(rhr: rhr, maxHr: maxHr)
                            } label: {
                                Label("Iniciar \(selectedSport.rawValue)", systemImage: "play.fill")
                                    .font(ImprovingFont.caption(14))
                                    .fontWeight(.bold)
                                    .foregroundColor(.white)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 13)
                                    .background(Capsule().fill(BevelColors.emeraldEnd))
                            }
                            .buttonStyle(.plain)
                        } else {
                            HStack(spacing: 10) {
                                Button {
                                    AppHaptics.lightImpact()
                                    isPaused.toggle()
                                } label: {
                                    Label(isPaused ? "Reanudar" : "Pausar", systemImage: isPaused ? "play.fill" : "pause.fill")
                                        .font(ImprovingFont.caption(13.5))
                                        .fontWeight(.bold)
                                        .foregroundColor(BevelColors.textPrimary)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 12)
                                        .background(Capsule().fill(BevelColors.cardSubtle))
                                }
                                .buttonStyle(.plain)

                                Button {
                                    AppHaptics.success()
                                    finishAndSave(rhr: rhr, maxHr: maxHr)
                                } label: {
                                    Label("Finalizar y guardar", systemImage: "stop.fill")
                                        .font(ImprovingFont.caption(13.5))
                                        .fontWeight(.bold)
                                        .foregroundColor(.white)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 12)
                                        .background(Capsule().fill(BevelColors.coralHigh))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(BevelColors.canvas)
            .navigationTitle("Entreno en vivo · Helio")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(isRunning ? "Descartar" : "Cerrar") {
                        stopTicker()
                        gpsTracker.stop()
                        dismiss()
                    }
                }
            }
            .onDisappear {
                stopTicker()
                gpsTracker.stop()
            }
        }
    }

    private func startWorkout(rhr: Double, maxHr: Double) {
        startDate = Date()
        elapsedSec = 0
        hrSamples = []
        zoneSeconds6 = [0, 0, 0, 0, 0, 0]
        isPaused = false
        isRunning = true
        if selectedSport.supportsOutdoorGps && enableGps {
            gpsTracker.start()
        }
        tickerTask?.cancel()
        tickerTask = Task { @MainActor in
            while !Task.isCancelled && isRunning {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard isRunning, !isPaused else { continue }
                elapsedSec += 1
                if let bpm = currentLiveHr, (30...235).contains(bpm) {
                    let ep = Int64(Date().timeIntervalSince1970)
                    hrSamples.append((ep, bpm))
                    let z = DualSensorFusionEngine.karvonenZoneIndex(bpm: Double(bpm), rhrRef: rhr, maxHr: maxHr)
                    zoneSeconds6[min(max(z, 0), 5)] += 1
                }
            }
        }
    }

    private func stopTicker() {
        tickerTask?.cancel()
        tickerTask = nil
        isRunning = false
    }

    private func finishAndSave(rhr: Double, maxHr: Double) {
        let endDate = Date()
        let startDt = startDate ?? endDate.addingTimeInterval(TimeInterval(-max(elapsedSec, 60)))
        let activeSec = max(elapsedSec, 60)
        let durMin = max(Int((Double(activeSec) / 60.0).rounded()), 1)
        let cal = Calendar.current
        let iso = AppFormatters.isoDayString(from: startDt, calendar: cal)
        let startEp = Int64(startDt.timeIntervalSince1970)
        let endEp = Int64(endDate.timeIntervalSince1970)

        stopTicker()
        gpsTracker.stop()

        // Downsample 1-Hz HR samples cleanly into 15-second / 1-minute points for chart & peak-anchored HRR
        var binned: [Int64: [Int]] = [:]
        for s in hrSamples {
            let bucket = (s.epoch / 15) * 15
            binned[bucket, default: []].append(s.bpm)
        }
        let timedHr: [TimedBiometricPoint] = binned.keys.sorted().map { ep in
            let vals = binned[ep] ?? []
            let mean = vals.isEmpty ? 0.0 : Double(vals.reduce(0, +)) / Double(vals.count)
            let c = cal.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: TimeInterval(ep)))
            let mod = ((c.hour ?? 0) * 60 + (c.minute ?? 0)) % 1440
            return TimedBiometricPoint(minuteOfDay: mod, value: (mean * 10.0).rounded() / 10.0, epochSec: ep)
        }

        let avgHr = hrSamples.isEmpty ? 0 : Int((Double(hrSamples.map(\.bpm).reduce(0, +)) / Double(hrSamples.count)).rounded())
        let minHr = hrSamples.map(\.bpm).min()
        let maxHrVal = hrSamples.map(\.bpm).max()
        let estKcal = avgHr >= 50
            ? DualSensorFusionEngine.estimateKeytelKcal(avgHr: Double(avgHr), durationMin: Double(activeSec) / 60.0, profile: store.userProfile)
            : durMin * 5
        let ws = WhoopPhysiologyEngine.computeWorkoutStrain(
            durationMin: durMin,
            kcal: estKcal,
            avgHrBpm: avgHr,
            rhrBpm: rhr,
            maxHrBpm: maxHr,
            banisterB: store.userProfile.sex.banisterB,
            hrSamples: timedHr,
            hrZoneSeconds6: zoneSeconds6
        )
        let peakHrr = WhoopPhysiologyEngine.computePeakAnchoredHeartRateRecovery(
            workoutHrSamples: timedHr,
            postWorkoutHrSamples: [],
            workoutEndEpochSec: endEp,
            rhrBpm: rhr,
            maxHrBpm: maxHr
        )
        let distKm: Double? = (selectedSport.supportsOutdoorGps && enableGps && gpsTracker.distanceMeters >= 50.0)
            ? ((gpsTracker.distanceMeters / 1000.0) * 100.0).rounded() / 100.0
            : nil
        let elevM: Double? = (gpsTracker.elevationGainMeters >= 2.0) ? gpsTracker.elevationGainMeters.rounded() : nil

        let sLbl = AppFormatters.hhmmString(from: startDt, calendar: cal)
        let eLbl = AppFormatters.hhmmString(from: endDate, calendar: cal)
        let item = EffortEventItem(
            id: "helio_live_wk_\(iso)_\(startEp)",
            title: "\(selectedSport.rawValue) (Helio)",
            timeRange: "\(sLbl) – \(eLbl)",
            durationMin: durMin,
            avgHrBpm: avgHr,
            strainScore: ws.strain21,
            strainPct: ws.strainPct,
            categoryLabel: selectedSport.categoryLabel,
            kcal: estKcal,
            distanceKm: distKm,
            elevationM: elevM,
            dateIso: iso,
            startEpochSec: startEp,
            hrZoneMinutes6: zoneSeconds6.map { Int((Double($0) / 60.0).rounded()) },
            hrRecovery1MinBpm: peakHrr?.hrr1MinBpm,
            activeDurationSec: activeSec,
            totalDurationSec: Int(max(endEp - startEp, Int64(activeSec))),
            minHrBpm: minHr,
            maxHrBpm: maxHrVal,
            sourceName: activeSourceLabel,
            hrZoneSeconds6: zoneSeconds6,
            hrSamples: timedHr,
            routePoints: gpsTracker.routePoints.isEmpty ? nil : gpsTracker.routePoints,
            hrRecovery2MinBpm: peakHrr?.hrr2MinBpm,
            hrRecoveryPeakHrBpm: peakHrr?.peakHrBpm,
            hrRecoveryAfter1MinBpm: peakHrr?.hrAt1MinBpm,
            hrRecoveryPeakEpochSec: peakHrr?.peakEpochSec
        )

        store.saveLiveHelioWorkout(item)
        var summaryParts = ["\(durMin) min", "\(estKcal) kcal", String(format: "Esfuerzo %.1f", ws.strain21)]
        if avgHr > 0 { summaryParts.append("\(avgHr) ppm media") }
        if let dk = distKm { summaryParts.append(String(format: "%.2f km", dk)) }
        savedConfirmation = summaryParts.joined(separator: " · ")
    }

    private func liveStatBox(title: String, value: String, tint: Color) -> some View {
        VStack(spacing: 2) {
            Text(title)
                .font(ImprovingFont.microLabel(8.5))
                .foregroundColor(BevelColors.textMuted)
            Text(value)
                .font(ImprovingFont.caption(12.5))
                .fontWeight(.bold)
                .monospacedDigit()
                .foregroundColor(tint)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(BevelColors.cardSubtle))
    }

    private func formatElapsed(_ sec: Int) -> String {
        let h = sec / 3600
        let m = (sec % 3600) / 60
        let s = sec % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
    }

    private func zoneName(_ z: Int) -> String {
        switch z {
        case 1: return "Zona 1 · Suave"
        case 2: return "Zona 2 · Aeróbica"
        case 3: return "Zona 3 · Tempo"
        case 4: return "Zona 4 · Umbral"
        case 5: return "Zona 5 · Máxima"
        default: return "Zona 0 · Reposo"
        }
    }

    private func zoneColor(_ z: Int) -> Color {
        switch z {
        case 1: return BevelColors.skyBlue
        case 2: return BevelColors.emeraldEnd
        case 3: return BevelColors.amberStart
        case 4: return BevelColors.orangeEnd
        case 5: return BevelColors.coralHigh
        default: return BevelColors.textMuted
        }
    }
}
