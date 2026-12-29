import SwiftUI
import WhoopBLE
import WhoopProtocol

// MARK: - 1. Gemelo Digital Circadiano (Forger-Jewett-Kronauer ODE + Higiene Lumínica + Calendario)

struct CircadianDigitalTwinDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    var store: ImprovingStore
    let snapshot: CircadianDigitalTwinSnapshot

    private var prcAccent: Color {
        switch snapshot.prcZone {
        case .advance: return AiRedesignPalette.primaryAccent
        case .deadZone: return DetailSemanticColors.recoveryGreen
        case .delay: return DetailSemanticColors.strainWarm
        }
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                // Header
                ZStack {
                    Text("Reloj Biológico")
                        .font(.system(size: 17.5, weight: .bold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                    HStack {
                        Spacer()
                        Button("Cerrar") { dismiss() }
                            .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(AiLiquidGlassCapsule())
                            .buttonStyle(.plain)
                    }
                }
                .padding(.top, 8)

                // Header / PRC Live Action Card
                AiSurfaceCard(cornerRadius: 22, borderColor: prcAccent.opacity(0.35), ambientTint: prcAccent) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 6) {
                            Image(systemName: snapshot.prcZone == .delay ? "moon.stars.fill" : (snapshot.prcZone == .advance ? "sun.max.fill" : "bolt.fill"))
                                .font(.system(size: 13, weight: .bold))
                                .foregroundColor(prcAccent)
                            Text(snapshot.prcZone.spanishLabel.uppercased())
                                .font(ImprovingFont.microLabel(10))
                                .foregroundColor(prcAccent)
                            Spacer()
                            if let dl = snapshot.watchDaylightMinutes, dl > 0 {
                                Text("☀ \(dl) min · Watch")
                                    .font(ImprovingFont.microLabel(10))
                                    .monospacedDigit()
                                    .foregroundColor(DetailSemanticColors.strainWarm)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Capsule().fill(AiRedesignPalette.nestedTile))
                            }
                        }

                        Text(snapshot.prcActionTitle)
                            .font(.system(size: 16.5, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)

                        Text(snapshot.prcActionDetail)
                            .font(ImprovingFont.body(13))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)

                        if let calSummary = snapshot.calendarAlignedSummary {
                            HStack(spacing: 7) {
                                Image(systemName: "calendar.badge.clock")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(DetailSemanticColors.recoveryGreen)
                                Text(calSummary)
                                    .font(ImprovingFont.caption(12))
                                    .fontWeight(.semibold)
                                    .foregroundColor(DetailSemanticColors.recoveryGreen)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(AiRedesignPalette.emeraldPillBg))
                        }
                    }
                    .padding(16)
                }

                // 24h Biological Phase Timeline Bar
                AiSurfaceCard(cornerRadius: 22) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("FASE BIOLÓGICA DE HOY (24 H)")
                            .font(ImprovingFont.microLabel(10))
                            .foregroundColor(AiRedesignPalette.textMuted)

                        Circadian24hTimelineBar(snapshot: snapshot)
                            .frame(height: 52)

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
                        .font(ImprovingFont.microLabel(9.5))
                        .monospacedDigit()
                        .foregroundColor(AiRedesignPalette.textMuted)
                    }
                    .padding(16)
                }

                // Key Circadian Landmarks Grid
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    landmarkTile(title: "MELATONINA (DLMO)", value: snapshot.dlmoLabel, subtitle: "Inicio subida melatonina", accent: AiRedesignPalette.primaryAccent)
                    landmarkTile(title: "PICO FUERZA / VBT", value: snapshot.peakStrengthLabel, subtitle: "Máxima velocidad y potencia", accent: DetailSemanticColors.recoveryGreen)
                    landmarkTile(title: "ZONA PROHIBIDA SUEÑO", value: snapshot.wakeMaintenanceLabel, subtitle: "Pico de alerta antes de DLMO", accent: DetailSemanticColors.strainWarm)
                    landmarkTile(title: "MÍNIMO BIOLÓGICO (Tmin)", value: snapshot.tMinLabel, subtitle: "Nadir térmico y cardíaco", accent: DetailSemanticColors.sleepBlue)
                }

                // Rhythm & Real Apple Watch Daylight Card
                AiSurfaceCard(cornerRadius: 22) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("RITMO BIOLÓGICO Y LUZ SOLAR")
                            .font(ImprovingFont.microLabel(10))
                            .foregroundColor(AiRedesignPalette.textMuted)

                        if let dl = snapshot.watchDaylightMinutes, dl > 0 {
                            metricRow("Luz solar exterior (Apple Watch)", value: "\(dl) min")
                        }
                        metricRow("Desfase respecto a tu base 7d", value: snapshot.phaseShiftMinutes == 0 ? "0 min (en fase)" : (snapshot.phaseShiftMinutes > 0 ? "+\(snapshot.phaseShiftMinutes) min (retrasado)" : "\(snapshot.phaseShiftMinutes) min (adelantado)"))
                        if let sj = snapshot.socialJetlagMinutes {
                            metricRow("Jetlag social (fin de semana)", value: "\(sj) min")
                        }
                    }
                    .padding(16)
                }

                // DLMO Haptic Cue Toggle
                AiSurfaceCard(cornerRadius: 20) {
                    Toggle(isOn: Binding(
                        get: { store.whoopCircadianDlmoHapticEnabled },
                        set: { store.setWhoopCircadianDlmoHaptic($0) }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Recordatorio háptico de melatonina (DLMO)")
                                .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.textPrimary)
                            Text("Pulso suave en \(store.whoopConnected ? "tu WHOOP" : (store.helioConnected ? "tu Helio Strap" : "tu pulsera")) al entrar en tu ventana de melatonina para recordarte bajar las luces.")
                                .font(ImprovingFont.caption(11))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                        }
                    }
                    .tint(AiRedesignPalette.activeGreen)
                    .padding(14)
                }

                Text("Motor: \(snapshot.modelConfidenceLabel)")
                    .font(ImprovingFont.caption(11))
                    .foregroundColor(AiRedesignPalette.textMuted)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 32)
        }
        .background(AiRedesignPalette.canvas.ignoresSafeArea())
    }

    private func landmarkTile(title: String, value: String, subtitle: String, accent: Color) -> some View {
        AiSurfaceCard(cornerRadius: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(ImprovingFont.microLabel(8.5))
                    .foregroundColor(AiRedesignPalette.textMuted)
                Text(value)
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(accent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Text(subtitle)
                    .font(ImprovingFont.caption(10.5))
                    .foregroundColor(AiRedesignPalette.textSecondary)
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(13)
        }
    }

    private func metricRow(_ label: String, value: String) -> some View {
        HStack {
            Text(label)
                .font(ImprovingFont.caption(12.5))
                .foregroundColor(AiRedesignPalette.textSecondary)
            Spacer()
            Text(value)
                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundColor(AiRedesignPalette.textPrimary)
        }
    }
}

private struct Circadian24hTimelineBar: View {
    let snapshot: CircadianDigitalTwinSnapshot

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let isTodayIso = snapshot.dateIso == AppFormatters.isoDayString(from: Date())
            let nowComps = Calendar.current.dateComponents([.hour, .minute], from: Date())
            let nowFrac = CGFloat((nowComps.hour ?? 12) * 60 + (nowComps.minute ?? 0)) / 1440.0

            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(AiRedesignPalette.nestedTile)
                    .frame(height: 22)

                spanBand(startMin: snapshot.peakStrengthStartMin, endMin: snapshot.peakStrengthEndMin, width: w, color: DetailSemanticColors.recoveryGreen.opacity(0.65))
                spanBand(startMin: snapshot.wakeMaintenanceStartMin, endMin: snapshot.wakeMaintenanceEndMin, width: w, color: DetailSemanticColors.strainWarm.opacity(0.55))

                Circle()
                    .fill(DetailSemanticColors.sleepBlue)
                    .frame(width: 10, height: 10)
                    .offset(x: max(0, min(w - 10, w * CGFloat(snapshot.tMinMinuteOfDay) / 1440.0 - 5)))

                Circle()
                    .fill(AiRedesignPalette.primaryAccent)
                    .frame(width: 10, height: 10)
                    .offset(x: max(0, min(w - 10, w * CGFloat(snapshot.dlmoMinuteOfDay) / 1440.0 - 5)))

                if isTodayIso {
                    Capsule()
                        .fill(AiRedesignPalette.textPrimary)
                        .frame(width: 2.5, height: 34)
                        .offset(x: max(0, min(w - 2.5, w * nowFrac - 1.25)))
                }
            }
            .frame(maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private func spanBand(startMin: Int, endMin: Int, width: CGFloat, color: Color) -> some View {
        let s = CGFloat(((startMin % 1440) + 1440) % 1440) / 1440.0
        let e = CGFloat(((endMin % 1440) + 1440) % 1440) / 1440.0
        if e > s {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(color)
                .frame(width: max(8, (e - s) * width), height: 22)
                .offset(x: s * width)
        } else {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(color)
                    .frame(width: max(6, (1.0 - s) * width), height: 22)
                    .offset(x: s * width)
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(color)
                    .frame(width: max(6, e * width), height: 22)
                    .offset(x: 0)
            }
        }
    }
}

// MARK: - 2. Biofeedback de Resonancia Vagal en Lazo Cerrado (PPG 437 Hz + Hápticos)

struct VagalResonanceBiofeedbackSheet: View {
    @Environment(\.dismiss) private var dismiss
    var store: ImprovingStore
    var bio: LiveBiofeedbackState
    var telemetry: LiveBleTelemetryState

    @State private var selectedSweepMode: Bool = false
    @State private var manualTargetRpm: Double = 5.5

    private var sheetTitle: String {
        (telemetry.isLiveOpticalStreaming || (store.whoopConnected && store.preferredWhoopModel == .whoop4))
            ? "Resonancia Vagal 437 Hz"
            : "Resonancia Vagal BLE"
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                // Header
                HStack {
                    Text(sheetTitle)
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                    Spacer()
                    Button("Cerrar") {
                        store.stopVagalResonanceSession()
                        dismiss()
                    }
                    .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                    .foregroundColor(AiRedesignPalette.textPrimary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(AiLiquidGlassCapsule())
                    .buttonStyle(.plain)
                }
                .padding(.top, 8)

                // Honest capability warning when Helio Strap BLE is connected without beat-to-beat R-R intervals
                if !store.whoopConnected && store.helioConnected && store.helioTelemetry.rrPacketsReceived == 0 {
                    AiSurfaceCard(cornerRadius: 16, borderColor: DetailSemanticColors.strainWarm.opacity(0.35)) {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "info.circle.fill")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(DetailSemanticColors.strainWarm)
                                .padding(.top, 1)
                            Text("Nota sobre Helio Strap: su transmisión BLE estándar (0x2A37) envía pulso BPM sin intervalos R-R latido a latido, por lo que la curva RSA en vivo puede permanecer plana. Tu VFC nocturna RMSSD completa se descarga igualmente en Modo Directo (0xFEE0), y Coach Cardio Zonas funciona 100 % en directo.")
                                .font(ImprovingFont.caption(11.5))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(12)
                    }
                }

                // 2-Segment Mode Capsule (Coherencia guiada | Descubrir frecuencia)
                HStack(spacing: 4) {
                    vagalModePill(title: "Coherencia guiada", active: !selectedSweepMode) {
                        if !bio.vagalActive { selectedSweepMode = false }
                    }
                    vagalModePill(title: "Descubrir frecuencia", active: selectedSweepMode) {
                        if !bio.vagalActive { selectedSweepMode = true }
                    }
                }
                .padding(4)
                .background(Capsule().fill(AiRedesignPalette.card))
                .overlay(Capsule().strokeBorder(AiRedesignPalette.cardBorder, lineWidth: 0.8))
                .opacity(bio.vagalActive ? 0.65 : 1.0)

                // Calibrated Resonance Pill
                if let savedRpm = store.personalVagalResonanceRpm {
                    AiSurfaceCard(cornerRadius: 16, borderColor: DetailSemanticColors.recoveryGreen.opacity(0.32)) {
                        HStack(spacing: 8) {
                            Image(systemName: "waveform.path.ecg")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(DetailSemanticColors.recoveryGreen)
                            Text(String(format: "Tu frecuencia de resonancia calibrada: %.1f rpm", locale: Locale(identifier: "es_ES"), savedRpm))
                                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.isDark ? DetailSemanticColors.recoveryGreen : AiRedesignPalette.textPrimary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 11)
                    }
                }

                // Main Breathing Orb + Live RSA Waveform Card
                AiSurfaceCard(cornerRadius: 22, ambientTint: AiRedesignPalette.primaryAccent) {
                    VStack(spacing: 16) {
                        let scale: CGFloat = {
                            guard bio.vagalActive else { return 0.96 }
                            let p = CGFloat(bio.vagalMetrics.phaseProgress)
                            return bio.vagalMetrics.breathPhase == .inhale ? (0.72 + 0.34 * p) : (1.06 - 0.34 * p)
                        }()
                        let orbDark = AiRedesignPalette.isDark
                        let orbTint = bio.vagalActive ? DetailSemanticColors.recoveryGreen : AiRedesignPalette.primaryAccent

                        ZStack {
                            // Soft bioluminescent outer halo
                            Circle()
                                .fill(
                                    RadialGradient(
                                        colors: [
                                            orbTint.opacity(orbDark ? 0.34 : 0.22),
                                            orbTint.opacity(orbDark ? 0.08 : 0.05),
                                            Color.clear
                                        ],
                                        center: .center,
                                        startRadius: 22,
                                        endRadius: 96
                                    )
                                )
                                .frame(width: 192, height: 192)
                                .scaleEffect(0.88 + (scale - 0.72) * 0.45)
                                .animation(.linear(duration: 0.14), value: scale)

                            // Smoked crystal containment ring
                            Circle()
                                .fill(AiRedesignPalette.glassCardGradient)
                                .frame(width: 166, height: 166)
                                .overlay(
                                    Circle()
                                        .strokeBorder(AiRedesignPalette.glassRimGradient(accent: orbTint), lineWidth: 1.0)
                                )

                            // 3D Liquid Glass Core Sphere
                            ZStack {
                                Circle()
                                    .fill(
                                        RadialGradient(
                                            colors: [
                                                Color.white.opacity(orbDark ? 0.42 : 0.55),
                                                orbTint,
                                                orbTint.opacity(orbDark ? 0.65 : 0.88)
                                            ],
                                            center: UnitPoint(x: 0.36, y: 0.28),
                                            startRadius: 4,
                                            endRadius: 64
                                        )
                                    )
                                // Curved glass dome specular crescent
                                Circle()
                                    .fill(
                                        LinearGradient(
                                            stops: [
                                                .init(color: Color.white.opacity(orbDark ? 0.46 : 0.62), location: 0.0),
                                                .init(color: Color.white.opacity(0.08), location: 0.36),
                                                .init(color: Color.clear, location: 0.62)
                                            ],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )
                                    )
                                    .padding(4)
                                Circle()
                                    .strokeBorder(
                                        LinearGradient(
                                            colors: [Color.white.opacity(0.65), orbTint.opacity(0.30)],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        ),
                                        lineWidth: 1.1
                                    )
                            }
                            .frame(width: 108, height: 108)
                            .shadow(color: orbTint.opacity(orbDark ? 0.55 : 0.30), radius: 16, y: 4)
                            .scaleEffect(scale)
                            .animation(.linear(duration: 0.14), value: scale)

                            VStack(spacing: 2) {
                                Text(bio.vagalActive ? bio.vagalMetrics.breathPhase.spanishLabel : "Listo")
                                    .font(.system(size: 16, weight: .bold, design: .rounded))
                                    .foregroundColor(AiRedesignPalette.primaryAccentOnSolid)
                                Text(String(format: "%.1f rpm", locale: Locale(identifier: "es_ES"), bio.vagalActive ? bio.vagalTargetRpm : manualTargetRpm))
                                    .font(.system(size: 12, weight: .medium, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundColor(AiRedesignPalette.primaryAccentOnSolid.opacity(0.88))
                                if bio.vagalActive {
                                    Text(formatClock(bio.vagalElapsedSec))
                                        .font(ImprovingFont.microLabel(10))
                                        .monospacedDigit()
                                        .foregroundColor(AiRedesignPalette.primaryAccentOnSolid.opacity(0.78))
                                }
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.top, 6)

                        if bio.vagalActive && bio.vagalIsSweepMode {
                            Text("Etapa \(bio.vagalStageIndex + 1)/\(VagalResonanceAnalyzer.sweepFrequenciesRpm.count) · probando \(String(format: "%.1f", locale: Locale(identifier: "es_ES"), bio.vagalTargetRpm)) rpm (45 s por nivel)")
                                .font(ImprovingFont.caption(11.5))
                                .foregroundColor(AiRedesignPalette.primaryAccent)
                        }

                        // Live Beat-to-Beat RSA Oscillation Box
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(alignment: .top, spacing: 8) {
                                Text((telemetry.isLiveOpticalStreaming || (store.whoopConnected && store.preferredWhoopModel == .whoop4))
                                     ? "OSCILACIÓN CARDÍACA RSA EN DIRECTO (PPG 437 HZ)"
                                     : "OSCILACIÓN CARDÍACA RSA EN DIRECTO (BLE R-R)")
                                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                    .foregroundColor(AiRedesignPalette.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer()
                                Text(telemetry.isLiveOpticalStreaming ? "437 Hz activo" : "BLE R-R")
                                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
                                    .foregroundColor(telemetry.isLiveOpticalStreaming ? DetailSemanticColors.recoveryGreen : DetailSemanticColors.strainWarm)
                                    .multilineTextAlignment(.trailing)
                            }

                            Canvas { ctx, size in
                                let pts = bio.vagalBeatHrTrace
                                var path = Path()
                                if pts.count >= 2 {
                                    let lo = (pts.min() ?? 50) - 2
                                    let hi = max((pts.max() ?? 80) + 2, lo + 6)
                                    let stepX = size.width / CGFloat(max(pts.count - 1, 1))
                                    for (i, hr) in pts.enumerated() {
                                        let x = CGFloat(i) * stepX
                                        let y = size.height * (1.0 - CGFloat((hr - lo) / (hi - lo)))
                                        if i == 0 { path.move(to: CGPoint(x: x, y: y)) } else { path.addLine(to: CGPoint(x: x, y: y)) }
                                    }
                                    ctx.stroke(path, with: .color(AiRedesignPalette.primaryAccent), style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                                } else {
                                    // Subtle resting coherence reference wave when idle
                                    let steps = 60
                                    let midY = size.height * 0.52
                                    let amp = size.height * 0.18
                                    for i in 0...steps {
                                        let frac = CGFloat(i) / CGFloat(steps)
                                        let x = frac * size.width
                                        let y = midY - sin(frac * .pi * 4.2) * amp
                                        if i == 0 { path.move(to: CGPoint(x: x, y: y)) } else { path.addLine(to: CGPoint(x: x, y: y)) }
                                    }
                                    ctx.stroke(path, with: .color(AiRedesignPalette.primaryAccent.opacity(0.45)), style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                                }
                            }
                            .frame(height: 62)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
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
                    .padding(16)
                }

                // Live 4-Metric Coherence Readout
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    statTile(title: "COHERENCIA", value: "\(bio.vagalMetrics.coherencePct) %", accent: DetailSemanticColors.recoveryGreen)
                    statTile(title: "SWING RSA", value: String(format: "+%.1f ppm", locale: Locale(identifier: "es_ES"), bio.vagalMetrics.rsaSwingBpm), accent: AiRedesignPalette.primaryAccent)
                    statTile(title: "VFC EN VIVO", value: bio.vagalMetrics.liveRmssdMs.map { "\(Int($0.rounded())) ms" } ?? "--", accent: AiRedesignPalette.textPrimary)
                    statTile(title: "PULSO", value: bio.vagalMetrics.liveBeatHrBpm.map { "\($0) ppm" } ?? "--", accent: DetailSemanticColors.hrCoral)
                }

                // Target Breathing Pace Slider Card
                if !selectedSweepMode && !bio.vagalActive {
                    AiSurfaceCard(cornerRadius: 20) {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("Ritmo respiratorio objetivo")
                                    .font(ImprovingFont.caption(13))
                                    .foregroundColor(AiRedesignPalette.textSecondary)
                                Spacer()
                                Text(String(format: "%.1f resp/min", locale: Locale(identifier: "es_ES"), manualTargetRpm))
                                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundColor(AiRedesignPalette.textPrimary)
                            }
                            Slider(value: $manualTargetRpm, in: 4.5...6.5, step: 0.5)
                                .tint(AiRedesignPalette.activeGreen)
                        }
                        .padding(14)
                    }
                }

                // Wrist Haptic Toggle Card
                AiSurfaceCard(cornerRadius: 20) {
                    Toggle(isOn: Binding(
                        get: { bio.vagalHapticPacingEnabled },
                        set: { bio.vagalHapticPacingEnabled = $0 }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Guía háptica en muñeca (ojos cerrados)")
                                .font(.system(size: 13.5, weight: .bold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.textPrimary)
                            Text("Pulso suave al inhalar y doble toque al exhalar en \(store.whoopConnected ? "tu WHOOP" : (store.helioConnected ? "tu Helio Strap" : "tu pulsera")).")
                                .font(ImprovingFont.caption(11.5))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                        }
                    }
                    .tint(AiRedesignPalette.activeGreen)
                    .padding(14)
                }

                if !bio.vagalSweepResults.isEmpty {
                    AiSurfaceCard(cornerRadius: 20) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("RESULTADOS DEL BARRIDO")
                                .font(ImprovingFont.microLabel(10))
                                .foregroundColor(AiRedesignPalette.textMuted)
                            ForEach(bio.vagalSweepResults) { st in
                                HStack {
                                    Text(String(format: "%.1f rpm", locale: Locale(identifier: "es_ES"), st.rpm))
                                        .font(.system(size: 13, weight: .bold, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundColor(AiRedesignPalette.textPrimary)
                                    Spacer()
                                    Text("Coherencia \(st.coherencePct)% · RSA \(String(format: "%.1f", locale: Locale(identifier: "es_ES"), st.rsaSwingBpm)) ppm")
                                        .font(ImprovingFont.caption(12))
                                        .monospacedDigit()
                                        .foregroundColor(AiRedesignPalette.textSecondary)
                                }
                            }
                        }
                        .padding(14)
                    }
                }

                // Start / Stop CTA
                Button {
                    AppHaptics.lightImpact()
                    if bio.vagalActive {
                        store.stopVagalResonanceSession()
                    } else {
                        store.startVagalResonanceSession(
                            sweepMode: selectedSweepMode,
                            targetRpm: selectedSweepMode ? nil : manualTargetRpm
                        )
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: bio.vagalActive ? "stop.circle.fill" : "play.circle.fill")
                        Text(bio.vagalActive ? "Finalizar sesión" : (selectedSweepMode ? "Iniciar barrido (3 min 45 s)" : "Iniciar biofeedback vagal"))
                    }
                    .font(.system(size: 14.5, weight: .bold, design: .rounded))
                    .foregroundColor(bio.vagalActive ? .white : AiRedesignPalette.activeGreenOnSolid)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(AiLiquidPrimaryPill(tint: bio.vagalActive ? DetailSemanticColors.hrCoral : AiRedesignPalette.activeGreen))
                }
                .buttonStyle(.plain)
                .disabled(!store.hasAnyLiveBandConnected || (store.whoopConnected && telemetry.isOffloadingHistory))
                .opacity((!store.hasAnyLiveBandConnected || (store.whoopConnected && telemetry.isOffloadingHistory)) ? 0.55 : 1.0)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 32)
        }
        .background(AiRedesignPalette.canvas.ignoresSafeArea())
        .onAppear {
            if let saved = store.personalVagalResonanceRpm {
                manualTargetRpm = saved
            }
        }
        .onDisappear {
            store.stopVagalResonanceSession()
        }
    }

    private func vagalModePill(title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button {
            AppHaptics.selection()
            action()
        } label: {
            Text(title)
                .font(.system(size: 12.5, weight: active ? .bold : .medium, design: .rounded))
                .foregroundColor(active ? AiRedesignPalette.textPrimary : AiRedesignPalette.textSecondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .background(
                    Group {
                        if active {
                            AiLiquidGlassCapsule()
                        }
                    }
                )
        }
        .buttonStyle(.plain)
    }

    private func formatClock(_ sec: Int) -> String {
        String(format: "%02d:%02d", sec / 60, sec % 60)
    }

    private func statTile(title: String, value: String, accent: Color) -> some View {
        AiSurfaceCard(cornerRadius: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(ImprovingFont.microLabel(9.5))
                    .foregroundColor(AiRedesignPalette.textMuted)
                Text(value)
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(accent)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
        }
    }
}

// MARK: - 3. Coach Silencioso de Zonas FC en Cardio (7 Patrones Hápticos)

struct CardioZoneHapticCoachSheet: View {
    @Environment(\.dismiss) private var dismiss
    var store: ImprovingStore
    var bio: LiveBiofeedbackState
    var telemetry: LiveBleTelemetryState

    @State private var selectedPreset: CardioZoneTargetPreset = .zone2

    private var currentStatusColor: Color {
        switch bio.cardioStatus {
        case .inZone: return DetailSemanticColors.recoveryGreen
        case .below: return DetailSemanticColors.strainWarm
        case .above: return DetailSemanticColors.hrCoral
        }
    }

    var body: some View {
        let norms = WhoopPhysiologyEngine.computePersonalizedNorms(profile: store.userProfile, observedPeakHrBpm: store.observedPeakHrBpm90d)
        let rhr = store.restingHrBpm > 30 ? store.restingHrBpm : norms.restingHrExpected
        let previewRange = selectedPreset.bpmRange(restingHr: rhr, maxHr: Double(max(norms.maxHrBpm, 150)))
        let liveBandBpm = store.activeLiveBandHrBpm ?? telemetry.liveHrBpm

        VStack(spacing: 0) {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    // Header
                    ZStack {
                        Text("Coach Cardio Háptico")
                            .font(.system(size: 18, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                        HStack {
                            Spacer()
                            Button("Listo") { dismiss() }
                                .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.textPrimary)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 7)
                                .background(AiLiquidGlassCapsule())
                                .buttonStyle(.plain)
                        }
                    }
                    .padding(.top, 8)

                    // Live BPM Status Card
                    AiSurfaceCard(cornerRadius: 22, borderColor: bio.cardioActive ? currentStatusColor.opacity(0.45) : nil, ambientTint: bio.cardioActive ? currentStatusColor : nil) {
                        VStack(spacing: 6) {
                            Text(bio.cardioActive ? bio.cardioStatus.spanishLabel.uppercased() : "COACH SILENCIOSO DE CARDIO")
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .tracking(0.6)
                                .foregroundColor(bio.cardioActive ? currentStatusColor : AiRedesignPalette.textSecondary)

                            Text(liveBandBpm.map { "\($0) ppm" } ?? "-- ppm")
                                .font(.system(size: 38, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(bio.cardioActive ? currentStatusColor : AiRedesignPalette.textPrimary)

                            Text(bio.cardioActive ? "Objetivo \(bio.cardioPreset.shortLabel): \(bio.cardioMinBpm)–\(bio.cardioMaxBpm) ppm" : "Rango \(selectedPreset.title): \(previewRange.minBpm)–\(previewRange.maxBpm) ppm")
                                .font(ImprovingFont.caption(12.5))
                                .monospacedDigit()
                                .foregroundColor(AiRedesignPalette.textSecondary)

                            if bio.cardioActive {
                                HStack(spacing: 14) {
                                    Label("\(bio.cardioInZonePct)% en zona", systemImage: "checkmark.circle.fill")
                                        .foregroundColor(DetailSemanticColors.recoveryGreen)
                                    Label(String(format: "%02d:%02d", bio.cardioElapsedSec / 60, bio.cardioElapsedSec % 60), systemImage: "timer")
                                        .foregroundColor(AiRedesignPalette.primaryAccent)
                                    Label("\(bio.cardioCuesSent) avisos", systemImage: "iphone.radiowaves.left.and.right")
                                        .foregroundColor(DetailSemanticColors.strainWarm)
                                }
                                .font(ImprovingFont.caption(11.5))
                                .monospacedDigit()
                                .padding(.top, 4)

                                if let cueText = bio.cardioLastCueText {
                                    Text(cueText)
                                        .font(ImprovingFont.caption(11.5))
                                        .foregroundColor(AiRedesignPalette.textSecondary)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(Capsule().fill(AiRedesignPalette.nestedTile))
                                }
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 20)
                        .padding(.horizontal, 16)
                    }

                    // Zone Selector Card
                    AiSurfaceCard(cornerRadius: 22) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("ELIGE TU ZONA OBJETIVO (KARVONEN)")
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .tracking(0.5)
                                .foregroundColor(AiRedesignPalette.textSecondary)

                            VStack(spacing: 8) {
                                ForEach(CardioZoneTargetPreset.allCases) { preset in
                                    let rng = preset.bpmRange(restingHr: rhr, maxHr: Double(max(norms.maxHrBpm, 150)))
                                    let active = (bio.cardioActive ? bio.cardioPreset : selectedPreset) == preset
                                    Button {
                                        AppHaptics.selection()
                                        selectedPreset = preset
                                    } label: {
                                        HStack {
                                            Text(preset.title)
                                                .font(.system(size: 14, weight: .bold, design: .rounded))
                                                .foregroundColor(active ? AiRedesignPalette.activeGreenOnSolid : AiRedesignPalette.textPrimary)
                                            Spacer()
                                            Text("\(rng.minBpm)–\(rng.maxBpm) ppm")
                                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                                                .monospacedDigit()
                                                .foregroundColor(active ? AiRedesignPalette.activeGreenOnSolid.opacity(0.92) : AiRedesignPalette.textSecondary)
                                        }
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 13)
                                        .background(
                                            Group {
                                                if active {
                                                    ZStack {
                                                        RoundedRectangle(cornerRadius: 15, style: .continuous)
                                                            .fill(AiRedesignPalette.activeGreen)
                                                        RoundedRectangle(cornerRadius: 15, style: .continuous)
                                                            .fill(
                                                                LinearGradient(
                                                                    colors: [Color.white.opacity(0.32), Color.clear],
                                                                    startPoint: .top,
                                                                    endPoint: .center
                                                                )
                                                            )
                                                    }
                                                    .shadow(color: AiRedesignPalette.activeGreen.opacity(AiRedesignPalette.isDark ? 0.36 : 0.22), radius: 9, y: 3)
                                                } else {
                                                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                                                        .fill(AiRedesignPalette.nestedTile)
                                                }
                                            }
                                        )
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 15, style: .continuous)
                                                .strokeBorder(active ? Color.white.opacity(0.38) : AiRedesignPalette.nestedBorder, lineWidth: 0.8)
                                        )
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(bio.cardioActive)
                                }
                            }
                        }
                        .padding(16)
                    }

                    // Tactile Language Legend Card
                    AiSurfaceCard(cornerRadius: 22) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("CÓDIGO TÁCTIL EN TU MUÑECA (SIN MIRAR PANTALLA)")
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .tracking(0.5)
                                .foregroundColor(AiRedesignPalette.textSecondary)

                            tactileCueRow(
                                icon: "iphone.radiowaves.left.and.right",
                                color: AiRedesignPalette.primaryAccent,
                                text: "2 toques suaves: estás por debajo de zona, sube un poco el ritmo."
                            )
                            tactileCueRow(
                                icon: "iphone.radiowaves.left.and.right",
                                color: DetailSemanticColors.strainWarm,
                                text: "3 toques firmes: estás por encima de zona, afloja el paso."
                            )
                            tactileCueRow(
                                icon: "checkmark.circle",
                                color: DetailSemanticColors.recoveryGreen,
                                text: "1 doble toque: volviste a la zona objetivo (enfriamiento 35 s anti-spam)."
                            )
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 20)
            }

            // Bottom Pinned CTA
            Button {
                AppHaptics.lightImpact()
                if bio.cardioActive {
                    store.stopCardioZoneCoach()
                } else {
                    store.startCardioZoneCoach(preset: selectedPreset)
                }
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: bio.cardioActive ? "stop.circle.fill" : "figure.run")
                        .font(.system(size: 14, weight: .bold))
                    Text(bio.cardioActive ? "Detener Coach de Zonas" : "Activar Coach en \(selectedPreset.shortLabel)")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                }
                .foregroundColor(bio.cardioActive ? .white : AiRedesignPalette.activeGreenOnSolid)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 15)
                .background(AiLiquidPrimaryPill(tint: bio.cardioActive ? DetailSemanticColors.hrCoral : AiRedesignPalette.activeGreen))
            }
            .buttonStyle(.plain)
            .disabled(!store.hasAnyLiveBandConnected)
            .opacity(store.hasAnyLiveBandConnected ? 1.0 : 0.55)
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 16)
        }
        .background(AiRedesignPalette.canvas.ignoresSafeArea())
        .onAppear {
            selectedPreset = bio.cardioPreset
        }
    }

    private func tactileCueRow(icon: String, color: Color, text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundColor(color)
                .frame(width: 18)
                .padding(.top, 1)
            Text(text)
                .font(ImprovingFont.caption(12.5))
                .foregroundColor(AiRedesignPalette.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - 4. Test Matutino Ortostático + Morfología Arterial (437 Hz)

struct OrthostaticTestSheet: View {
    @Environment(\.dismiss) private var dismiss
    var store: ImprovingStore
    var bio: LiveBiofeedbackState
    var telemetry: LiveBleTelemetryState

    private var phaseTitle: String {
        switch bio.orthoPhase {
        case .idle:
            return (telemetry.isLiveOpticalStreaming || (store.whoopConnected && store.preferredWhoopModel == .whoop4))
                ? "Protocolo de 2 minutos (SNC + Onda 437 Hz)"
                : "Protocolo de 2 minutos (SNC + BLE R-R)"
        case .supine: return "Fase 1 · Quédate tumbado y relajado"
        case .transition: return "¡Ponte de pie suavemente ahora!"
        case .standing: return "Fase 2 · De pie, quieto y respirando normal"
        case .completed: return "Test ortostático completado"
        }
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                // Header
                ZStack {
                    Text("Test Ortostático SNC")
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                    HStack {
                        Spacer()
                        Button("Cerrar") {
                            if bio.orthoActive { store.cancelOrthostaticTest() }
                            dismiss()
                        }
                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .background(AiLiquidGlassCapsule())
                        .buttonStyle(.plain)
                    }
                }
                .padding(.top, 8)

                // Honest capability warning when Helio Strap BLE is connected without beat-to-beat R-R intervals
                if !store.whoopConnected && store.helioConnected && store.helioTelemetry.rrPacketsReceived == 0 {
                    AiSurfaceCard(cornerRadius: 16, borderColor: DetailSemanticColors.strainWarm.opacity(0.35)) {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "info.circle.fill")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(DetailSemanticColors.strainWarm)
                                .padding(.top, 1)
                            Text("Nota sobre Helio Strap: el protocolo BLE en vivo de Helio (0x2A37) solo emite BPM sin intervalos R-R, por lo que el Ratio 30:15 latido a latido requiere WHOOP o banda R-R. Puedes seguir usando ΔFC ortostático y tu VFC nocturna completa vía 0xFEE0.")
                                .font(ImprovingFont.caption(11.5))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(12)
                    }
                }

                // Active Protocol Hero Card
                AiSurfaceCard(cornerRadius: 22, ambientTint: bio.orthoActive ? DetailSemanticColors.recoveryGreen : AiRedesignPalette.primaryAccent) {
                    VStack(spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(bio.orthoActive ? AiRedesignPalette.emeraldPillBg : AiRedesignPalette.bluePillBg)
                                .frame(width: 50, height: 50)
                            Image(systemName: bio.orthoPhase == .standing ? "figure.stand" : (bio.orthoPhase == .supine ? "bed.double.fill" : "waveform.path.ecg"))
                                .font(.system(size: 22, weight: .semibold))
                                .foregroundColor(bio.orthoActive ? DetailSemanticColors.recoveryGreen : AiRedesignPalette.primaryAccent)
                        }

                        Text(phaseTitle)
                            .font(.system(size: 16.5, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                            .multilineTextAlignment(.center)

                        if bio.orthoActive {
                            Text("\(bio.orthoPhaseRemainingSec) s")
                                .font(.system(size: 46, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(bio.orthoPhase == .transition ? DetailSemanticColors.strainWarm : DetailSemanticColors.recoveryGreen)

                            HStack(spacing: 14) {
                                Text("Tumbado: \(bio.orthoSupineBeatsCount) lat.")
                                Text("De pie: \(bio.orthoStandingBeatsCount) lat.")
                            }
                            .font(ImprovingFont.caption(12))
                            .monospacedDigit()
                            .foregroundColor(AiRedesignPalette.textSecondary)
                        } else {
                            Text((telemetry.isLiveOpticalStreaming || (store.whoopConnected && store.preferredWhoopModel == .whoop4))
                                 ? "60 s tumbado en reposo, vibración en muñeca para incorporarte y 60 s de pie quieto. Mide fatiga real del SNC (ΔFC + Ratio 30:15) y onda dicrótica a 437 Hz."
                                 : "60 s tumbado en reposo, vibración para incorporarte y 60 s de pie quieto. Mide fatiga real del SNC (ΔFC + Ratio 30:15) mediante intervalos R-R en directo.")
                                .font(ImprovingFont.caption(12.5))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                                .multilineTextAlignment(.center)
                                .lineSpacing(2.5)
                        }

                        if let err = bio.orthoErrorText {
                            Text(err)
                                .font(ImprovingFont.caption(12))
                                .foregroundColor(DetailSemanticColors.hrCoral)
                                .multilineTextAlignment(.center)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 20)
                    .padding(.horizontal, 18)
                }

                // Start / Cancel Primary CTA
                Button {
                    AppHaptics.lightImpact()
                    if bio.orthoActive {
                        store.cancelOrthostaticTest()
                    } else {
                        store.startOrthostaticTest()
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: bio.orthoActive ? "xmark.circle.fill" : "play.circle")
                            .font(.system(size: 15, weight: .bold))
                        Text(bio.orthoActive ? "Cancelar test" : "Iniciar test ortostático (2 min)")
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                    }
                    .foregroundColor(bio.orthoActive ? .white : AiRedesignPalette.primaryAccentOnSolid)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(AiLiquidPrimaryPill(tint: bio.orthoActive ? DetailSemanticColors.hrCoral : AiRedesignPalette.primaryAccent))
                }
                .buttonStyle(.plain)
                .disabled(!store.hasAnyLiveBandConnected || (store.whoopConnected && telemetry.isOffloadingHistory))
                .opacity((!store.hasAnyLiveBandConnected || (store.whoopConnected && telemetry.isOffloadingHistory)) ? 0.55 : 1.0)

                // Latest Result
                if let res = bio.orthoLatestResult ?? store.orthostaticTestHistory.first {
                    orthostaticResultCard(res)
                }

                // Recent History
                if store.orthostaticTestHistory.count > 1 {
                    AiSurfaceCard(cornerRadius: 20) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("HISTORIAL RECIENTE")
                                .font(ImprovingFont.microLabel(10))
                                .foregroundColor(AiRedesignPalette.textMuted)
                            ForEach(store.orthostaticTestHistory.prefix(5)) { rec in
                                HStack {
                                    Text(rec.dateIso)
                                        .font(ImprovingFont.caption(12))
                                        .monospacedDigit()
                                        .foregroundColor(AiRedesignPalette.textSecondary)
                                    Spacer()
                                    Text("\(Int(rec.supineHrBpm.rounded())) → \(Int(rec.standingHrBpm.rounded())) ppm (+\(Int(rec.deltaHrBpm.rounded()))) · \(rec.verdict.rawValue)")
                                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundColor(AiRedesignPalette.textPrimary)
                                }
                            }
                        }
                        .padding(14)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 32)
        }
        .background(AiRedesignPalette.canvas.ignoresSafeArea())
        .onDisappear {
            if bio.orthoActive { store.cancelOrthostaticTest() }
        }
    }

    private func orthostaticResultCard(_ rec: OrthostaticTestRecord) -> some View {
        let pillBg: Color = {
            switch rec.verdict {
            case .optimal: return AiRedesignPalette.activeGreen
            case .moderateFatigue: return DetailSemanticColors.strainWarm
            case .sympatheticOverload, .parasympatheticFatigue: return DetailSemanticColors.hrCoral
            }
        }()
        let pillFg: Color = rec.verdict == .optimal ? AiRedesignPalette.activeGreenOnSolid : .white
        let accent: Color = {
            switch rec.verdict {
            case .optimal: return DetailSemanticColors.recoveryGreen
            case .moderateFatigue: return DetailSemanticColors.strainWarm
            case .sympatheticOverload, .parasympatheticFatigue: return DetailSemanticColors.hrCoral
            }
        }()

        return AiSurfaceCard(cornerRadius: 22, borderColor: accent.opacity(0.32)) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(rec.verdict.rawValue.uppercased())
                        .font(.system(size: 11, weight: .bold, design: .rounded))
                        .foregroundColor(pillFg)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(pillBg))
                    Spacer()
                    Text(rec.dateIso)
                        .font(ImprovingFont.caption(12))
                        .monospacedDigit()
                        .foregroundColor(AiRedesignPalette.textSecondary)
                }

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    orthoMetricTile("Tumbado", "\(Int(rec.supineHrBpm.rounded())) ppm", valueColor: AiRedesignPalette.textPrimary)
                    orthoMetricTile("De pie", "\(Int(rec.standingHrBpm.rounded())) ppm", valueColor: AiRedesignPalette.textPrimary)
                    orthoMetricTile("Δ Ortost.", "+\(Int(rec.deltaHrBpm.rounded())) ppm", valueColor: accent)
                    if let r = rec.ewingRatio3015 {
                        orthoMetricTile("Ratio 30:15", String(format: "%.2f", locale: Locale(identifier: "es_ES"), r), valueColor: AiRedesignPalette.textPrimary)
                    }
                }

                Text(rec.interpretation)
                    .font(ImprovingFont.caption(12.5))
                    .foregroundColor(AiRedesignPalette.textSecondary)
                    .lineSpacing(2.5)
                    .fixedSize(horizontal: false, vertical: true)

                if let aw = rec.arterialWaveform {
                    Divider().background(AiRedesignPalette.divider)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("ONDA ARTERIAL PPG 437 HZ (EXPERIMENTAL)")
                            .font(ImprovingFont.microLabel(9.5))
                            .foregroundColor(AiRedesignPalette.primaryAccent)
                        HStack {
                            Text("Índice reflexión dicrótica: \(String(format: "%.1f", locale: Locale(identifier: "es_ES"), aw.reflectionIndexPct))%")
                            Spacer()
                            Text("Δt \(aw.peakToDicroticMs) ms · \(aw.averagedCyclesCount) ciclos")
                        }
                        .font(ImprovingFont.caption(12))
                        .monospacedDigit()
                        .foregroundColor(AiRedesignPalette.textPrimary)
                        Text("\(aw.trendLabel) · indicador de tendencia en muñeca, no diagnóstico médico.")
                            .font(ImprovingFont.caption(10.5))
                            .foregroundColor(AiRedesignPalette.textMuted)
                    }
                }
            }
            .padding(16)
        }
    }

    private func orthoMetricTile(_ title: String, _ val: String, valueColor: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(ImprovingFont.caption(11.5))
                .foregroundColor(AiRedesignPalette.textSecondary)
            Text(val)
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundColor(valueColor)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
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

// MARK: - 5. Compact Fitness BioLab Quick Launch Bar (Isolated Observation on LiveBiofeedbackState!)

struct FitnessWhoopBioLabBar: View {
    var bio: LiveBiofeedbackState
    let onOpenCardioCoach: () -> Void
    let onOpenVagal: () -> Void
    let onOpenOrthostatic: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Button(action: onOpenCardioCoach) {
                AiSurfaceCard(cornerRadius: 16, borderColor: bio.cardioActive ? DetailSemanticColors.recoveryGreen.opacity(0.50) : nil) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(bio.cardioActive ? DetailSemanticColors.recoveryGreen : AiRedesignPalette.primaryAccent.opacity(0.45))
                                .frame(width: 6.5, height: 6.5)
                            Text(bio.cardioActive ? "Cardio \(bio.cardioPreset.shortLabel)" : "Zonas FC")
                                .font(.system(size: 12.5, weight: .bold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.textPrimary)
                                .lineLimit(1)
                        }
                        Text(bio.cardioActive ? "\(bio.cardioInZonePct)% en zona" : "Háptico cardio")
                            .font(ImprovingFont.caption(10.5))
                            .foregroundColor(bio.cardioActive ? DetailSemanticColors.recoveryGreen : AiRedesignPalette.textSecondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 10)
                }
            }
            .buttonStyle(.plain)

            Button(action: onOpenVagal) {
                AiSurfaceCard(cornerRadius: 16, borderColor: bio.vagalActive ? DetailSemanticColors.recoveryGreen.opacity(0.50) : nil) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 5) {
                            Image(systemName: "wind")
                                .font(.system(size: 10.5, weight: .bold))
                                .foregroundColor(DetailSemanticColors.recoveryGreen)
                            Text("Vagal")
                                .font(.system(size: 12.5, weight: .bold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.textPrimary)
                                .lineLimit(1)
                        }
                        Text("PPG 437 Hz")
                            .font(ImprovingFont.caption(10.5))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 10)
                }
            }
            .buttonStyle(.plain)

            Button(action: onOpenOrthostatic) {
                AiSurfaceCard(cornerRadius: 16, borderColor: bio.orthoActive ? AiRedesignPalette.primaryAccent.opacity(0.50) : nil) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 5) {
                            Image(systemName: "figure.stand")
                                .font(.system(size: 10.5, weight: .bold))
                                .foregroundColor(AiRedesignPalette.primaryAccent)
                            Text("SNC")
                                .font(.system(size: 12.5, weight: .bold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.textPrimary)
                                .lineLimit(1)
                        }
                        Text("Ortostático")
                            .font(ImprovingFont.caption(10.5))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 10)
                }
            }
            .buttonStyle(.plain)
        }
    }
}
