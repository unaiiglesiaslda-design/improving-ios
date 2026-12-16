import SwiftUI

typealias WatchVitalsEnergyView = WatchEnergyDetailView

// MARK: - 1. Stress Detail View (Photos 030..032)

struct WatchStressDetailView: View {
    @EnvironmentObject var store: WatchStore
    @EnvironmentObject var liveHr: WatchLiveHRMonitor
    var liveBpm: Int? = nil

    var body: some View {
        let snap = (store.snapshot?.isStale() == true) ? nil : store.snapshot
        let score = snap?.stressScore
        let dateTxt = snap?.shortDateLabel ?? snap?.dateLabel ?? "Hoy"
        let lastHrv = snap?.lastDaytimeHrvMs ?? snap?.hrvMs ?? liveHr.latestHrvMs
        let lastHr = liveHr.currentBpm ?? liveBpm ?? snap?.lastDaytimeHrBpm ?? snap?.restingHrBpm.map { Int($0.rounded()) } ?? liveHr.latestRestingHrBpm.map { Int($0.rounded()) }
        let highMin = snap?.stressHighMin ?? 0
        let medMin = snap?.stressMediumMin ?? 0
        let lowMin = snap?.stressLowMin ?? 0
        let curve = snap?.stressCurve24h ?? []

        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(score.map { "\($0)" } ?? "—")
                        .font(.system(size: 32, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(.white)
                    Text(dateTxt)
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundColor(.white.opacity(0.9))
                }

                if curve.isEmpty {
                    Text("Sincroniza con iPhone para ver la curva de estrés de 24 h.")
                        .font(.system(size: 11.5, design: .rounded))
                        .foregroundColor(WatchPalette.textSecondary)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.06)))
                } else {
                    WatchTimeline24hChartView(
                        points: curve,
                        events: snap?.stressEvents24h ?? [],
                        currentValue: score,
                        isEnergyMode: false
                    )
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(lastHrv.map { "\(Int($0.rounded())) ms" } ?? "— ms")
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(.white)
                    Text("Última VFC")
                        .font(.system(size: 13.5, weight: .medium, design: .rounded))
                        .foregroundColor(WatchPalette.textSecondary)
                }
                .padding(.top, 4)

                Divider().opacity(0.25)

                VStack(alignment: .leading, spacing: 2) {
                    Text(lastHr.map { "\($0) ppm" } ?? "— ppm")
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(.white)
                    Text("Última FC")
                        .font(.system(size: 13.5, weight: .medium, design: .rounded))
                        .foregroundColor(WatchPalette.textSecondary)
                }

                Divider().opacity(0.25)

                VStack(alignment: .leading, spacing: 8) {
                    Text("Últimas 24 horas")
                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                        .foregroundColor(WatchPalette.textSecondary)

                    stressZoneRow(color: WatchPalette.strainCoral, label: "Alto", minutes: highMin)
                    stressZoneRow(color: WatchPalette.recoveryAmber, label: "Medio", minutes: medMin)
                    stressZoneRow(color: WatchPalette.energyTeal, label: "Bajo", minutes: lowMin)
                }
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 14)
        }
        .navigationTitle("Estrés")
        .containerBackground(
            LinearGradient(
                colors: [WatchPalette.stressBgTop, Color.black],
                startPoint: .top,
                endPoint: .bottom
            ),
            for: .navigation
        )
    }

    private func stressZoneRow(color: Color, label: String, minutes: Int) -> some View {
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
}

// MARK: - 2. Energy Detail View (Photos 033..037)

struct WatchEnergyDetailView: View {
    @EnvironmentObject var store: WatchStore

    var body: some View {
        let snap = (store.snapshot?.isStale() == true) ? nil : store.snapshot
        let energy = snap?.energyPct
        let dateTxt = snap?.shortDateLabel ?? snap?.dateLabel ?? "Hoy"
        let charged = snap?.energyChargedPct ?? 0
        let drained = snap?.energyDrainedPct ?? 0
        let events = snap?.energyEvents24h ?? []
        let curve = snap?.energyCurve24h ?? []

        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(energy.map { "\($0)%" } ?? "—%")
                        .font(.system(size: 32, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(.white)
                    Text(dateTxt)
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundColor(.white.opacity(0.9))
                }

                if curve.isEmpty {
                    Text("Sincroniza con iPhone para ver tu batería corporal de 24 h.")
                        .font(.system(size: 11.5, design: .rounded))
                        .foregroundColor(WatchPalette.textSecondary)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.06)))
                } else {
                    WatchTimeline24hChartView(
                        points: curve,
                        events: snap?.stressEvents24h ?? [],
                        currentValue: energy,
                        isEnergyMode: true,
                        rechargeSpans: snap?.energyRechargeSpans ?? []
                    )
                }

                // +Charged | -Drained split summary (Photo 034)
                HStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("+\(charged)%")
                            .font(.system(size: 21, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(WatchPalette.energyLime)
                        Text("Cargado")
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .foregroundColor(WatchPalette.textSecondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Rectangle()
                        .fill(Color.white.opacity(0.18))
                        .frame(width: 0.8, height: 38)
                        .padding(.horizontal, 8)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("-\(drained)%")
                            .font(.system(size: 21, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(WatchPalette.strainCoral)
                        Text("Gastado")
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .foregroundColor(WatchPalette.textSecondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.vertical, 4)

                Divider().opacity(0.25)

                Text("Últimas 24 horas")
                    .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                    .foregroundColor(WatchPalette.textSecondary)

                if events.isEmpty {
                    Text("Sin eventos de energía registrados aún.")
                        .font(.system(size: 12, design: .rounded))
                        .foregroundColor(WatchPalette.textMuted)
                } else {
                    ForEach(events) { ev in
                        VStack(alignment: .leading, spacing: 0) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(ev.title)
                                    .font(.system(size: 15, weight: .bold, design: .rounded))
                                    .foregroundColor(.white)
                                Text(ev.timeRange)
                                    .font(.system(size: 13, weight: .medium, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundColor(WatchPalette.textSecondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 9)
                            .background(WatchPalette.cardSurfaceElevated)

                            if ev.showFooter && ev.deltaPct != 0 {
                                HStack {
                                    Text(ev.deltaPct > 0 ? "Cargado" : "Gastado")
                                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                                        .foregroundColor(WatchPalette.textSecondary)
                                    Spacer()
                                    Text(ev.deltaPct > 0 ? "+\(ev.deltaPct)%" : "\(ev.deltaPct)%")
                                        .font(.system(size: 13.5, weight: .bold, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundColor(ev.deltaPct > 0 ? WatchPalette.energyLime : WatchPalette.strainCoral)
                                }
                                .padding(.horizontal, 11)
                                .padding(.vertical, 7)
                                .background(WatchPalette.cardSurface)
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                }
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 14)
        }
        .navigationTitle("Energía")
        .containerBackground(Color.black, for: .navigation)
    }
}

// MARK: - 3. Health Monitor Metric Detail View (Photos 038..039)

struct WatchHealthMetricDetailView: View {
    let metric: WatchHealthMetricDetail

    var body: some View {
        let statusColor = WatchPalette.vitalSeverityColor(metric.severity)

        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(metric.valueText)
                        .font(.system(size: metric.id == "sleep" ? 23 : 30, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(.white)
                    if !metric.unitText.isEmpty {
                        Text(metric.unitText)
                            .font(.system(size: 16, weight: .semibold, design: .rounded))
                            .foregroundColor(WatchPalette.textSecondary)
                    }
                }

                Text(metric.statusLabel)
                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
                    .foregroundColor(statusColor)

                if !metric.points.isEmpty {
                    WatchHealthBandChartView(
                        points: metric.points,
                        bandLow: metric.bandLow,
                        bandHigh: metric.bandHigh
                    )
                }

                WatchIntervalPill(
                    rangeText: metric.bandLabel,
                    bandColor: WatchPalette.recoveryGreen
                )

                if !metric.trends.isEmpty {
                    Text("Análisis de tendencias")
                        .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                        .foregroundColor(WatchPalette.textSecondary)
                        .padding(.top, 6)

                    VStack(spacing: 8) {
                        ForEach(metric.trends) { row in
                            HStack(spacing: 6) {
                                Text("\(row.periodDays) día(s)")
                                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
                                    .foregroundColor(.white)
                                Spacer()
                                Text(row.deltaText)
                                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundColor(WatchPalette.textSecondary)
                                trendArrowCircle(direction: row.direction, tone: row.tone)
                            }
                        }
                    }
                } else {
                    Text("Sincroniza varios días en iPhone para ver las tendencias de 3 a 90 días.")
                        .font(.system(size: 11, design: .rounded))
                        .foregroundColor(WatchPalette.textMuted)
                        .padding(.top, 4)
                }
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 14)
        }
        .navigationTitle(metric.shortTitle)
        .containerBackground(
            LinearGradient(
                colors: [WatchPalette.healthBgTop, Color(red: 0.03, green: 0.08, blue: 0.05)],
                startPoint: .top,
                endPoint: .bottom
            ),
            for: .navigation
        )
    }

    private func trendArrowCircle(direction: String, tone: String) -> some View {
        let icon: String = direction == "up" ? "arrow.up" : (direction == "down" ? "arrow.down" : "arrow.right")
        let bg: Color = {
            if direction == "flat" { return Color.white.opacity(0.22) }
            if tone == "positive" { return WatchPalette.hydrationBlue }
            return WatchPalette.strainAmber
        }()
        return Image(systemName: icon)
            .font(.system(size: 9.5, weight: .bold))
            .foregroundColor(direction == "flat" ? Color.black.opacity(0.75) : .black)
            .frame(width: 18, height: 18)
            .background(Circle().fill(bg))
    }
}
