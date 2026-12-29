import SwiftUI
import AppleWatchReader

// MARK: - 3. Redesigned Sueño Detail Screen (Light & OLED Dark — 100% Interactive & Dynamic Colors)

struct SuenoDetailScreen: View {
    @Environment(\.colorScheme) private var colorScheme
    var store: ImprovingStore
    let onBack: () -> Void
    let onOpenSleepNeed: () -> Void
    let onOpenSleepSession: () -> Void
    var onOpenTrend: ((EffortTrendItem) -> Void)? = nil

    @State private var showShareSheet: Bool = false
    @State private var editingNap: NapSessionRecord? = nil

    private func compactSleepDuration(_ text: String) -> String {
        text.replacingOccurrences(of: " min", with: " m")
    }

    var body: some View {
        let _ = colorScheme
        let avail = store.dataAvailability
        let sess = store.currentDaySummary?.sleepSession
        let needBreakdown = store.tonightSleepNeedBreakdown
        let needMin = needBreakdown.totalMin
        let needText = "\(needMin / 60) h \(String(format: "%02d", needMin % 60)) min"
        let consistencyOpt = store.sleepConsistencyPct
        let napMinToday = store.napMinutesToday
        let pendingNaps = store.pendingNapSessionsToday
        let confirmedNaps = store.confirmedNapSessionsToday
        let sleepEventCount = (avail.hasSleepData ? 1 : 0) + confirmedNaps.count
        let sleepColor = DetailSemanticColors.sleepColor(pct: store.displaySleepPercent, hasData: avail.hasSleepData)

        ScrollView(showsIndicators: false) {
            LazyVStack(alignment: .leading, spacing: 14) {
                DetailPillarTopBar(
                    dateLabel: store.dateLabel,
                    canGoNextDay: store.dayOffset > 0,
                    onBack: onBack,
                    onPrevDay: { store.shiftDay(1) },
                    onNextDay: { if store.dayOffset > 0 { store.shiftDay(-1) } },
                    rightPrimaryIcon: "square.and.arrow.up",
                    onRightPrimary: { showShareSheet = true },
                    rightSecondaryIcon: "alarm",
                    onRightSecondary: onOpenSleepNeed
                )
                .padding(.top, 6)

                // Title + Dynamic Sleep Score Summary Row
                HStack(alignment: .firstTextBaseline) {
                    Text("Sueño")
                        .font(.system(size: 23, weight: .bold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                    Spacer()
                    if avail.hasSleepData {
                        Text("\(store.displaySleepPercent)% · \(store.sleepStatusText)")
                            .font(ImprovingFont.caption(12.5))
                            .fontWeight(.semibold)
                            .foregroundColor(sleepColor)
                    } else {
                        Text("Sin sueño registrado")
                            .font(ImprovingFont.caption(12.5))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                    }
                }

                // Hero Split: Dynamic Sleep Ring Left + En la cama / Duración Stacked Right
                HStack(spacing: 14) {
                    DetailPillarRing(
                        progress: avail.hasSleepData ? Double(store.displaySleepPercent) / 100.0 : 0.0,
                        centerText: avail.hasSleepData ? "\(store.displaySleepPercent)%" : "--",
                        subtitle: avail.hasSleepData ? store.sleepStatusText : "Sin sueño",
                        accentColor: sleepColor,
                        subtitleColor: avail.hasSleepData ? sleepColor : AiRedesignPalette.textSecondary,
                        hasData: avail.hasSleepData,
                        size: 148,
                        lineWidth: 12.5
                    )
                    .padding(.leading, 4)

                    VStack(spacing: 10) {
                        DetailHeroStatCard(
                            title: "En la cama",
                            value: compactSleepDuration(store.sleepInBedText),
                            icon: "bed.double",
                            iconColor: sleepColor
                        )
                        DetailHeroStatCard(
                            title: "Duración",
                            value: compactSleepDuration(store.sleepDurationText),
                            icon: "clock",
                            iconColor: sleepColor
                        )
                    }
                }

                // Quick 2-Column Row: Consistencia + Siesta (+ Añadir)
                HStack(spacing: 11) {
                    AiSurfaceCard(cornerRadius: 18) {
                        HStack(alignment: .center) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Consistencia")
                                    .font(ImprovingFont.caption(12))
                                    .foregroundColor(AiRedesignPalette.textSecondary)
                                Text(consistencyOpt.map { "\($0)%" } ?? "--")
                                    .font(.system(size: 19, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundColor(AiRedesignPalette.textPrimary)
                            }
                            Spacer()
                            Image(systemName: "calendar")
                                .font(.system(size: 16, weight: .medium))
                                .foregroundColor(AiRedesignPalette.primaryAccent)
                        }
                        .padding(.horizontal, 15)
                        .padding(.vertical, 13)
                    }

                    Button {
                        AppHaptics.selection()
                        onOpenSleepNeed()
                    } label: {
                        AiSurfaceCard(cornerRadius: 18) {
                            HStack(alignment: .center) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("Siesta")
                                        .font(ImprovingFont.caption(12))
                                        .foregroundColor(AiRedesignPalette.textSecondary)
                                    Text(napMinToday > 0 ? "\(napMinToday) min" : "+ Añadir")
                                        .font(.system(size: 18, weight: .bold, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundColor(napMinToday > 0 ? DetailSemanticColors.recoveryGreen : AiRedesignPalette.primaryAccent)
                                }
                                Spacer()
                                Image(systemName: "moon")
                                    .font(.system(size: 16, weight: .medium))
                                    .foregroundColor(AiRedesignPalette.primaryAccent)
                            }
                            .padding(.horizontal, 15)
                            .padding(.vertical, 13)
                        }
                    }
                    .buttonStyle(.plain)
                }

                if !pendingNaps.isEmpty {
                    ForEach(pendingNaps) { nap in
                        PendingNapConfirmationCard(
                            nap: nap,
                            onConfirm: {
                                AppHaptics.success()
                                withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                                    store.confirmNapSession(id: nap.id)
                                }
                            },
                            onDismiss: {
                                AppHaptics.selection()
                                withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                                    store.dismissNapSession(id: nap.id)
                                }
                            }
                        )
                    }
                }

                // Redesigned Sleep AI Coaching Card
                DetailInlineAiCoachingCard(
                    section: .sueno,
                    store: store,
                    accentTint: AiRedesignPalette.primaryAccent,
                    accentSoftBg: AiRedesignPalette.bluePillBg
                )

                // Alineación circadiana Card (when real sleep exists)
                if avail.hasSleepData {
                    redesignedCircadianCard()
                    DetailNocturnalHrCurveCard(store: store)
                }

                // Cronología del sueño Card (Sueño principal + CTA button + confirmed naps)
                AiSurfaceCard(cornerRadius: 22) {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(alignment: .firstTextBaseline) {
                            Text("Cronología del sueño")
                                .font(.system(size: 15.5, weight: .bold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.textPrimary)
                            Spacer()
                            Text(sleepEventCount == 1 ? "1 evento" : "\(sleepEventCount) eventos")
                                .font(ImprovingFont.caption(12))
                                .monospacedDigit()
                                .foregroundColor(AiRedesignPalette.textSecondary)
                        }

                        if avail.hasSleepData {
                            Button {
                                AppHaptics.selection()
                                onOpenSleepSession()
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "moon")
                                        .font(.system(size: 15.5, weight: .semibold))
                                        .foregroundColor(AiRedesignPalette.primaryAccent)
                                        .frame(width: 38, height: 38)
                                        .background(Circle().fill(AiRedesignPalette.bluePillBg))

                                    VStack(alignment: .leading, spacing: 2.5) {
                                        Text("Sueño principal")
                                            .font(.system(size: 14.5, weight: .semibold, design: .rounded))
                                            .foregroundColor(AiRedesignPalette.textPrimary)
                                        let rangePart: String? = (sess?.startTimeLabel != nil && sess?.endTimeLabel != nil)
                                            ? "\(sess!.startTimeLabel!) – \(sess!.endTimeLabel!)"
                                            : nil
                                        let meta = [rangePart, "\(store.displaySleepPercent)%", store.sleepDurationText]
                                            .compactMap { $0 }
                                            .joined(separator: " · ")
                                        Text(meta)
                                            .font(ImprovingFont.caption(11.5))
                                            .monospacedDigit()
                                            .foregroundColor(AiRedesignPalette.textSecondary)
                                            .lineLimit(1)
                                    }
                                    Spacer(minLength: 4)
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundColor(AiRedesignPalette.textMuted)
                                }
                                .padding(.horizontal, 13)
                                .padding(.vertical, 12)
                                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(AiRedesignPalette.nestedTile))
                                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))
                            }
                            .buttonStyle(.plain)

                            Button {
                                AppHaptics.selection()
                                onOpenSleepSession()
                            } label: {
                                Text("Abrir fases y constantes nocturnas")
                                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                                    .foregroundColor(AiRedesignPalette.primaryAccentOnSolid)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12.5)
                                    .background(Capsule().fill(AiRedesignPalette.primaryAccent))
                            }
                            .buttonStyle(.plain)
                        } else if confirmedNaps.isEmpty {
                            Text("No se registró ningún bloque de sueño en esta fecha.")
                                .font(ImprovingFont.body(13.5))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }

                        if !confirmedNaps.isEmpty {
                            VStack(spacing: 9) {
                                ForEach(confirmedNaps) { nap in
                                    Button {
                                        AppHaptics.selection()
                                        editingNap = nap
                                    } label: {
                                        VStack(alignment: .leading, spacing: 7) {
                                            HStack(spacing: 12) {
                                                Image(systemName: "powersleep")
                                                    .font(.system(size: 15.5, weight: .semibold))
                                                    .foregroundColor(AiRedesignPalette.emeraldPillFg)
                                                    .frame(width: 38, height: 38)
                                                    .background(Circle().fill(AiRedesignPalette.emeraldPillBg))

                                                VStack(alignment: .leading, spacing: 2.5) {
                                                    HStack(spacing: 6) {
                                                        Text("Siesta · \(nap.durationMinutes) min")
                                                            .font(.system(size: 14.5, weight: .semibold, design: .rounded))
                                                            .foregroundColor(AiRedesignPalette.textPrimary)
                                                        Text(nap.source.displayBadge)
                                                            .font(ImprovingFont.microLabel(9))
                                                            .foregroundColor(AiRedesignPalette.bluePillFg)
                                                            .padding(.horizontal, 6)
                                                            .padding(.vertical, 2)
                                                            .background(Capsule().fill(AiRedesignPalette.bluePillBg))
                                                    }
                                                    let hrPart = nap.avgHrBpm.map { "\(Int($0.rounded())) ppm · " } ?? ""
                                                    Text("\(nap.timeRangeLabel()) · \(hrPart)+\(nap.estimatedEnergyRechargePct)% Energía · −\(nap.sleepCreditMinutes) min")
                                                        .font(ImprovingFont.caption(11.5))
                                                        .monospacedDigit()
                                                        .foregroundColor(AiRedesignPalette.textSecondary)
                                                        .lineLimit(1)
                                                }
                                                Spacer(minLength: 4)
                                                Image(systemName: "slider.horizontal.3")
                                                    .font(.system(size: 12))
                                                    .foregroundColor(AiRedesignPalette.textMuted)
                                            }

                                            if nap.isLateOrLongCircadianWarning() {
                                                HStack(spacing: 5) {
                                                    Image(systemName: "clock.badge.exclamationmark")
                                                        .font(.system(size: 11))
                                                        .foregroundColor(AiRedesignPalette.amberPillFg)
                                                    Text("Siesta tardía o larga: puede suavizar ligeramente la presión de sueño nocturna.")
                                                        .font(ImprovingFont.caption(11))
                                                        .foregroundColor(AiRedesignPalette.amberPillFg)
                                                        .fixedSize(horizontal: false, vertical: true)
                                                }
                                            }
                                        }
                                        .padding(.horizontal, 13)
                                        .padding(.vertical, 11)
                                        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(AiRedesignPalette.nestedTile))
                                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                    .padding(16)
                }

                // Redesigned Sleep Schedule Summary Card (ONLY when real recorded sleep schedule exists!)
                if let realSched = store.realSleepScheduleLabels {
                    Button {
                        AppHaptics.selection()
                        onOpenSleepNeed()
                    } label: {
                        AiSurfaceCard(cornerRadius: 22) {
                            VStack(spacing: 14) {
                                HStack(spacing: 10) {
                                    VStack(spacing: 4) {
                                        Text("Relajación")
                                            .font(ImprovingFont.caption(11.5))
                                            .foregroundColor(AiRedesignPalette.textSecondary)
                                        Text(realSched.windDown)
                                            .font(.system(size: 19, weight: .bold, design: .rounded))
                                            .monospacedDigit()
                                            .foregroundColor(AiRedesignPalette.textPrimary)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(AiRedesignPalette.nestedTile))
                                    .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))

                                    VStack(spacing: 4) {
                                        Text("Dormir objetivo")
                                            .font(ImprovingFont.caption(11.5))
                                            .foregroundColor(AiRedesignPalette.textSecondary)
                                        Text(realSched.bedtime)
                                            .font(.system(size: 19, weight: .bold, design: .rounded))
                                            .monospacedDigit()
                                            .foregroundColor(AiRedesignPalette.textPrimary)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(AiRedesignPalette.nestedTile))
                                    .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))
                                }

                                VStack(spacing: 9) {
                                    HStack {
                                        Text("Despertar objetivo")
                                            .font(ImprovingFont.caption(13))
                                            .foregroundColor(AiRedesignPalette.textSecondary)
                                        Spacer()
                                        Text(realSched.wakeTime)
                                            .font(.system(size: 14.5, weight: .bold, design: .rounded))
                                            .monospacedDigit()
                                            .foregroundColor(AiRedesignPalette.textPrimary)
                                    }
                                    HStack {
                                        Text("Necesidad esta noche")
                                            .font(ImprovingFont.caption(13))
                                            .foregroundColor(AiRedesignPalette.textSecondary)
                                        Spacer()
                                        Text(needText)
                                            .font(.system(size: 14.5, weight: .bold, design: .rounded))
                                            .monospacedDigit()
                                            .foregroundColor(AiRedesignPalette.primaryAccent)
                                    }
                                }
                                .padding(.horizontal, 2)
                            }
                            .padding(16)
                        }
                    }
                    .buttonStyle(.plain)
                }

                // 2-Column Tendencias Grid
                Text("Tendencias")
                    .font(.system(size: 17.5, weight: .bold, design: .rounded))
                    .foregroundColor(AiRedesignPalette.textPrimary)
                    .padding(.top, 4)

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 11), GridItem(.flexible(), spacing: 11)], spacing: 11) {
                    ForEach(store.sleepTrends) { item in
                        DetailTrendGridCard(trend: item) {
                            onOpenTrend?(item)
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 150)
        }
        .background(AiRedesignPalette.canvas.ignoresSafeArea())
        .sheet(isPresented: $showShareSheet) {
            ShareSummaryCardSheet(store: store, kind: .sleep, onClose: { showShareSheet = false })
        }
        .sheet(item: $editingNap) { nap in
            NapEditModalSheet(
                nap: nap,
                onSave: { newStart, newEnd in
                    store.updateNapSession(id: nap.id, startEpochSec: newStart, endEpochSec: newEnd)
                    editingNap = nil
                },
                onDelete: {
                    store.dismissNapSession(id: nap.id)
                    editingNap = nil
                },
                onClose: { editingNap = nil }
            )
        }
    }

    private func redesignedCircadianCard() -> some View {
        let snap = store.circadianAndLatencySnapshot
        let alignGood = (snap.alignmentPct ?? 0) >= 78
        let latencyGood: Bool = {
            guard let m = snap.estimatedLatencyMinutes else { return false }
            return (8...22).contains(m)
        }()

        return AiSurfaceCard(cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center) {
                    Text("Alineación circadiana")
                        .font(.system(size: 15.5, weight: .bold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                    Spacer()
                    if let align = snap.alignmentPct {
                        Text("\(align)% alineado")
                            .font(ImprovingFont.caption(11.5))
                            .fontWeight(.semibold)
                            .monospacedDigit()
                            .foregroundColor(alignGood ? AiRedesignPalette.emeraldPillFg : AiRedesignPalette.amberPillFg)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(alignGood ? AiRedesignPalette.emeraldPillBg : AiRedesignPalette.amberPillBg))
                    }
                }

                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Latencia de sueño")
                            .font(ImprovingFont.caption(11.5))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                        Text(snap.estimatedLatencyMinutes.map { "\($0) min" } ?? "--")
                            .font(.system(size: 18, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(AiRedesignPalette.textPrimary)
                        Text(snap.latencyStatus)
                            .font(ImprovingFont.caption(11))
                            .foregroundColor(latencyGood ? DetailSemanticColors.recoveryGreen : AiRedesignPalette.textSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(AiRedesignPalette.nestedTile))
                    .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Punto medio")
                            .font(ImprovingFont.caption(11.5))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                        Text(snap.lastNightMidpointLabel ?? "--:--")
                            .font(.system(size: 18, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(AiRedesignPalette.textPrimary)
                        Text(snap.typicalMidpointLabel.map { "Habitual: \($0)" } ?? "Calibrando base")
                            .font(ImprovingFont.caption(11))
                            .monospacedDigit()
                            .foregroundColor(AiRedesignPalette.textSecondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(AiRedesignPalette.nestedTile))
                    .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))
                }

                Text(snap.summaryText)
                    .font(ImprovingFont.caption(12))
                    .foregroundColor(AiRedesignPalette.textSecondary)
                    .lineSpacing(1.5)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
        }
    }
}

// MARK: - Redesigned Interactive Nocturnal HR Curve Card (Always Open, Touch-Scrubbable, Light & Dark)

private struct DetailNocturnalHrCurveCard: View {
    var store: ImprovingStore
    @State private var selectedIdx: Int? = nil

    var body: some View {
        let report = store.nocturnalHrMorphology(for: store.selectedDateIso)

        AiSurfaceCard(cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2.5) {
                        Text("Curva nocturna de FC")
                            .font(.system(size: 15.5, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                        if let r = report {
                            Text("Restaurador \(r.restorativePct)% · Mín. \(Int(r.nadirHrBpm.rounded())) ppm · \(r.nadirTimeLabel)")
                                .font(ImprovingFont.caption(11.5))
                                .monospacedDigit()
                                .foregroundColor(AiRedesignPalette.textSecondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                        } else {
                            Text("Análisis de descenso cardíaco nocturno")
                                .font(ImprovingFont.caption(11.5))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                        }
                    }
                    Spacer(minLength: 4)
                    if let r = report {
                        let pColor = DetailSemanticColors.harmonizedTrendLineColor(hex: r.pattern.accentHex)
                        Text(r.pattern.title)
                            .font(ImprovingFont.caption(11.5))
                            .fontWeight(.semibold)
                            .foregroundColor(pColor)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(pColor.opacity(AiRedesignPalette.isDark ? 0.16 : 0.14)))
                    }
                }

                if let r = report {
                    nocturnalCurvePlot(report: r)

                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                        nocturnalMetricTile(
                            label: "Sueño restaurador",
                            value: r.restorativeFormatted,
                            detail: "\(r.restorativePct)% del sueño",
                            accent: r.restorativePct >= 65 ? DetailSemanticColors.recoveryGreen : (r.restorativePct >= 45 ? DetailSemanticColors.strainWarm : DetailSemanticColors.hrCoral)
                        )
                        nocturnalMetricTile(
                            label: "Dip nocturno",
                            value: r.dipPct.map { String(format: "%.1f%%", locale: AppFormatters.esLocale, $0) } ?? "--",
                            detail: r.dipClass?.shortBadge ?? "Requiere FC diurna",
                            accent: r.dipClass.map { DetailSemanticColors.harmonizedTrendLineColor(hex: $0.accentHex) } ?? AiRedesignPalette.textSecondary
                        )
                        nocturnalMetricTile(
                            label: "Tiempo al mínimo",
                            value: r.minutesToNadirFormatted,
                            detail: "\(Int(r.nadirHrBpm.rounded())) ppm (\(Int((r.nadirFractionOfNight * 100).rounded()))%)",
                            accent: AiRedesignPalette.primaryAccent
                        )
                        nocturnalMetricTile(
                            label: "Micro-despertares",
                            value: "\(r.silentArousalsCount)",
                            detail: r.silentArousalsCount == 0
                                ? "Sin picos ocultos"
                                : (r.hasHighDensitySampling ? "Picos ocultos (5 min)" : "Picos detectados"),
                            accent: r.silentArousalsCount <= 1 ? DetailSemanticColors.recoveryGreen : (r.silentArousalsCount <= 3 ? DetailSemanticColors.strainWarm : DetailSemanticColors.hrCoral)
                        )
                    }
                } else {
                    HStack(alignment: .top, spacing: 9) {
                        Image(systemName: "moon.zzz")
                            .font(.system(size: 14))
                            .foregroundColor(AiRedesignPalette.textMuted)
                            .padding(.top, 1)
                        Text("Se necesitan al menos 6 lecturas reales de FC durante el sueño (mín. 90 min) para calcular el Dip %, la morfología de la curva y las horas restauradoras.")
                            .font(ImprovingFont.caption(12))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(AiRedesignPalette.nestedTile))
                }
            }
            .padding(16)
        }
        .onChange(of: store.selectedDateIso) { _, _ in
            selectedIdx = nil
        }
    }

    private func nocturnalCurvePlot(report: NocturnalHrMorphologyReport) -> some View {
        let pts = report.points
        let minHrRaw = min(pts.map(\.hrBpm).min() ?? 45, report.restorativeThresholdBpm)
        let maxHrRaw = max(pts.map(\.hrBpm).max() ?? 75, report.restorativeThresholdBpm + 4)
        let minHr = max(30.0, floor(minHrRaw - 4.0))
        let maxHr = ceil(maxHrRaw + 4.0)
        let hrSpan = max(maxHr - minHr, 10.0)
        let maxElapsed = max(pts.last?.elapsedMinutes ?? 1.0, 1.0)
        let activeIdx: Int? = selectedIdx.flatMap { pts.indices.contains($0) ? $0 : nil }
        let nadirIdx = pts.indices.min(by: { pts[$0].hrBpm < pts[$1].hrBpm })
        let peakArousalIdx = pts.indices.filter { pts[$0].isSilentArousal }.max(by: { pts[$0].hrBpm < pts[$1].hrBpm })
        let startLabel = pts.first.map { AutonomicDeepInsightsEngine.formatMinute($0.minuteOfDay) } ?? ""
        let endLabel = pts.last.map { AutonomicDeepInsightsEngine.formatMinute($0.minuteOfDay) } ?? ""

        return VStack(spacing: 8) {
            if let sel = activeIdx {
                let p = pts[sel]
                let timeStr = AutonomicDeepInsightsEngine.formatMinute(p.minuteOfDay)
                let bpmInt = Int(p.hrBpm.rounded())
                let statusText: String = p.isSilentArousal ? "Micro-despertar" : (p.isRestorative ? "Restauradora" : "Sobre umbral")
                let statusColor: Color = p.isSilentArousal ? DetailSemanticColors.strainWarm : (p.isRestorative ? DetailSemanticColors.recoveryGreen : AiRedesignPalette.primaryAccent)
                HStack(spacing: 8) {
                    Text(timeStr)
                        .font(ImprovingFont.caption(11.5))
                        .fontWeight(.bold)
                        .monospacedDigit()
                        .foregroundColor(AiRedesignPalette.textPrimary)
                    Text("\(bpmInt) ppm")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(statusColor)
                    Spacer()
                    Text(statusText)
                        .font(ImprovingFont.caption(10.5))
                        .fontWeight(.semibold)
                        .foregroundColor(statusColor)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(statusColor.opacity(0.14)))
                    Button {
                        selectedIdx = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 13))
                            .foregroundColor(AiRedesignPalette.textMuted)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(AiRedesignPalette.nestedTile))
            }

            GeometryReader { geo in
                let w = max(geo.size.width, 1)
                let h = max(geo.size.height, 1)
                let padTop: CGFloat = 10
                let padBot: CGFloat = 10
                let plotH = max(h - padTop - padBot, 20)

                let xFor: (Double) -> CGFloat = { elapsed in
                    CGFloat(elapsed / maxElapsed) * w
                }
                let yFor: (Double) -> CGFloat = { bpm in
                    let frac = (bpm - minHr) / hrSpan
                    return padTop + plotH * CGFloat(1.0 - min(max(frac, 0.0), 1.0))
                }
                let threshY = yFor(report.restorativeThresholdBpm)
                let lineColor = DetailSemanticColors.sleepBlue

                Canvas { ctx, _ in
                    // Dashed restorative threshold line
                    var dashPath = Path()
                    dashPath.move(to: CGPoint(x: 0, y: threshY))
                    dashPath.addLine(to: CGPoint(x: w, y: threshY))
                    ctx.stroke(
                        dashPath,
                        with: .color(AiRedesignPalette.textMuted.opacity(0.45)),
                        style: StrokeStyle(lineWidth: 1.0, dash: [4, 4])
                    )

                    guard pts.count >= 2 else { return }

                    var linePath = Path()
                    var fillPath = Path()
                    let firstPt = CGPoint(x: xFor(pts[0].elapsedMinutes), y: yFor(pts[0].hrBpm))
                    linePath.move(to: firstPt)
                    fillPath.move(to: CGPoint(x: firstPt.x, y: h - padBot))
                    fillPath.addLine(to: firstPt)

                    for i in 1..<pts.count {
                        let p = CGPoint(x: xFor(pts[i].elapsedMinutes), y: yFor(pts[i].hrBpm))
                        linePath.addLine(to: p)
                        fillPath.addLine(to: p)
                    }
                    if let last = pts.last {
                        fillPath.addLine(to: CGPoint(x: xFor(last.elapsedMinutes), y: h - padBot))
                        fillPath.closeSubpath()
                    }

                    ctx.fill(
                        fillPath,
                        with: .linearGradient(
                            Gradient(colors: [lineColor.opacity(AiRedesignPalette.isDark ? 0.16 : 0.12), Color.clear]),
                            startPoint: CGPoint(x: 0, y: padTop),
                            endPoint: CGPoint(x: 0, y: h - padBot)
                        )
                    )
                    ctx.stroke(
                        linePath,
                        with: .color(lineColor),
                        style: StrokeStyle(lineWidth: 2.1, lineCap: .round, lineJoin: .round)
                    )

                    // Highlight highest arousal peak dot (warm ochre)
                    if let pIdx = peakArousalIdx, pIdx < pts.count {
                        let c = CGPoint(x: xFor(pts[pIdx].elapsedMinutes), y: yFor(pts[pIdx].hrBpm))
                        let r: CGFloat = 3.5
                        ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), with: .color(DetailSemanticColors.strainWarm))
                    }

                    // Highlight nadir minimum dot (green)
                    if let nIdx = nadirIdx, nIdx < pts.count {
                        let c = CGPoint(x: xFor(pts[nIdx].elapsedMinutes), y: yFor(pts[nIdx].hrBpm))
                        let r: CGFloat = 4.0
                        ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), with: .color(DetailSemanticColors.recoveryGreen))
                    }

                    // Active touch scrub cursor
                    if let sel = activeIdx, sel < pts.count {
                        let sx = xFor(pts[sel].elapsedMinutes)
                        let sy = yFor(pts[sel].hrBpm)
                        var vLine = Path()
                        vLine.move(to: CGPoint(x: sx, y: padTop * 0.5))
                        vLine.addLine(to: CGPoint(x: sx, y: h - padBot * 0.5))
                        ctx.stroke(vLine, with: .color(AiRedesignPalette.textSecondary.opacity(0.55)), style: StrokeStyle(lineWidth: 1.1, dash: [3, 3]))
                        let r: CGFloat = 4.8
                        ctx.fill(Path(ellipseIn: CGRect(x: sx - r, y: sy - r, width: r * 2, height: r * 2)), with: .color(AiRedesignPalette.card))
                        ctx.stroke(Path(ellipseIn: CGRect(x: sx - r, y: sy - r, width: r * 2, height: r * 2)), with: .color(lineColor), lineWidth: 2.0)
                    }
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { val in
                            let dx = abs(val.translation.width)
                            let dy = abs(val.translation.height)
                            guard (dx < 8 && dy < 8) || (dx >= dy * 0.65) else { return }
                            let tx = min(max(val.location.x, 0), w)
                            if let nearest = pts.indices.min(by: { abs(xFor(pts[$0].elapsedMinutes) - tx) < abs(xFor(pts[$1].elapsedMinutes) - tx) }) {
                                if selectedIdx != nearest {
                                    AppHaptics.selection()
                                    selectedIdx = nearest
                                }
                            }
                        }
                )
            }
            .frame(height: 112)

            // Bottom timestamps (`03:20` | `10:05 (Mín.)` | `10:45`)
            HStack {
                Text(startLabel)
                    .font(ImprovingFont.caption(11))
                    .monospacedDigit()
                    .foregroundColor(AiRedesignPalette.textSecondary)
                Spacer()
                Text("\(report.nadirTimeLabel) (Mín.)")
                    .font(ImprovingFont.caption(11))
                    .fontWeight(.semibold)
                    .monospacedDigit()
                    .foregroundColor(DetailSemanticColors.recoveryGreen)
                Spacer()
                Text(endLabel)
                    .font(ImprovingFont.caption(11))
                    .monospacedDigit()
                    .foregroundColor(AiRedesignPalette.textSecondary)
            }
        }
    }

    private func nocturnalMetricTile(label: String, value: String, detail: String, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 3.5) {
            Text(label)
                .font(ImprovingFont.caption(11))
                .foregroundColor(AiRedesignPalette.textSecondary)
                .lineLimit(1)
            Text(value)
                .font(.system(size: 16.5, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundColor(accent)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(detail)
                .font(ImprovingFont.caption(11))
                .monospacedDigit()
                .foregroundColor(AiRedesignPalette.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.82)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(AiRedesignPalette.nestedTile))
        .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))
    }
}

// MARK: - 3B. Redesigned Sueño Principal Detail Screen (Light & OLED Dark — Interactive Hypnogram + Overnight Vitals)

struct SleepSessionDetailScreen: View {
    @Environment(\.colorScheme) private var colorScheme
    var store: ImprovingStore
    let onBack: () -> Void
    let onOpenSleepNeed: () -> Void

    @State private var selectedVital: OvernightVitalTab = .vfc
    @State private var showWatchComparisonOverlay: Bool = false
    @State private var scrollCollapseSignal: Int = 0
    @State private var aiInsight: MetricFloatingAiInsight = MetricFloatingAiInsight(
        shortPillText: "Analizando sueño…",
        expandedHeadline: "LECTURA DE TU SUEÑO",
        shortExpandedMessage: "",
        expandedMessage: "",
        structureIndex: 0,
        variationSeed: 1
    )

    private struct SubRatingItem: Identifiable {
        let id: String
        let ratingText: String
        let label: String
        let fillFrac: Double
        let color: Color
    }

    private func formatHMS(_ sec: Int) -> String {
        let h = sec / 3600
        let m = (sec % 3600) / 60
        let s = sec % 60
        return String(format: "%d:%02d:%02d", h, m, s)
    }

    private func ratingFor(score: Double, good: Double, ok: Double) -> (String, Color, Double) {
        if score >= good { return ("Excelente", DetailSemanticColors.sleepBlue, 0.88) }
        if score >= ok { return ("Aceptable", DetailSemanticColors.strainWarm, 0.56) }
        return ("Deficiente", DetailSemanticColors.hrCoral, 0.24)
    }

    private func shortDayMonthNumeric(from date: Date) -> String {
        let c = Calendar.current.dateComponents([.day, .month], from: date)
        return String(format: "%02d/%02d", c.day ?? 1, c.month ?? 1)
    }

    var body: some View {
        let _ = colorScheme
        let isDark = AiRedesignPalette.isDark
        let d = store.currentDaySummary
        let sess = d?.hasRecordedSleep == true ? d?.sleepSession : nil
        let asleepMin = d?.hasRecordedSleep == true ? (d?.asleepMinutes ?? 0) : 0
        let inBedMin = d?.hasRecordedSleep == true ? (d?.inBedMinutes ?? 0) : 0
        let sleepPct = store.validSleepPct(for: d)
        let sleepColor = DetailSemanticColors.sleepColor(pct: sleepPct ?? 0, hasData: sleepPct != nil)

        // Build quality sub-ratings ONLY for measured variables
        let subRatings: [SubRatingItem] = {
            var list: [SubRatingItem] = []
            if asleepMin > 0 {
                let r = ratingFor(score: Double(asleepMin), good: 420, ok: 360)
                list.append(SubRatingItem(id: "dur", ratingText: r.0, label: "Duración", fillFrac: r.2, color: r.1))
            }
            if let dip = sess?.hrDipPct {
                let r = ratingFor(score: dip, good: 12, ok: 6)
                list.append(SubRatingItem(id: "dip", ratingText: r.0, label: "Bajada FC", fillFrac: r.2, color: r.1))
            }
            let remSec = sess?.remSeconds ?? (d?.remMinutes.flatMap { $0 > 0 ? $0 * 60 : nil })
            if let rs = remSec, rs > 0, asleepMin > 0 {
                let pct = Double(rs) / Double(asleepMin * 60) * 100.0
                let r = ratingFor(score: pct, good: 18, ok: 12)
                list.append(SubRatingItem(id: "rem", ratingText: r.0, label: "Sueño REM", fillFrac: r.2, color: r.1))
            }
            let deepSec = sess?.deepSeconds ?? (d?.deepMinutes.flatMap { $0 > 0 ? $0 * 60 : nil })
            if let ds = deepSec, ds > 0, asleepMin > 0 {
                let pct = Double(ds) / Double(asleepMin * 60) * 100.0
                let r = ratingFor(score: pct, good: 14, ok: 8)
                list.append(SubRatingItem(id: "deep", ratingText: r.0, label: "Profundo", fillFrac: r.2, color: r.1))
            }
            if let eff = sess?.efficiencyPct {
                let r = ratingFor(score: Double(eff), good: 90, ok: 80)
                list.append(SubRatingItem(id: "eff", ratingText: r.0, label: "Eficiencia", fillFrac: r.2, color: r.1))
            }
            if let cont = sess?.continuityPct {
                let r = ratingFor(score: Double(cont), good: 88, ok: 72)
                list.append(SubRatingItem(id: "cont", ratingText: r.0, label: "Continuidad", fillFrac: r.2, color: r.1))
            }
            return list
        }()

        // Real measured stage durations + refined Light/Dark stage colors matching SleepHypnogramStepChart
        let awakeSec = sess?.awakeSeconds ?? (d?.awakeMinutes.flatMap { $0 > 0 ? $0 * 60 : nil })
        let remSec = sess?.remSeconds ?? (d?.remMinutes.flatMap { $0 > 0 ? $0 * 60 : nil })
        let coreSec = sess?.coreSeconds ?? (d?.coreMinutes.flatMap { $0 > 0 ? $0 * 60 : nil })
        let deepSec = sess?.deepSeconds ?? (d?.deepMinutes.flatMap { $0 > 0 ? $0 * 60 : nil })
        let totalStageSec = (awakeSec ?? 0) + (remSec ?? 0) + (coreSec ?? 0) + (deepSec ?? 0)

        let awakeCol = isDark ? Color(hex: 0xD99254) : Color(hex: 0xC68A57)
        let remCol = isDark ? Color(hex: 0x5BC47D) : Color(hex: 0x629C76)
        let coreCol = isDark ? Color(hex: 0x6BA3F4) : Color(hex: 0x7A96B0)
        let deepCol = isDark ? Color(hex: 0x4E6E9E) : Color(hex: 0x455E78)

        let hasAsleepStages = (remSec ?? 0) > 0 || (coreSec ?? 0) > 0 || (deepSec ?? 0) > 0
        let stageCards: [(title: String, sec: Int, color: Color, typicalRange: ClosedRange<Double>, rangeLabel: String)] = [
            (awakeSec ?? (hasAsleepStages ? 0 : nil)).map { ("Vigilia", $0, awakeCol, 0.00...0.10, "0–10%") },
            remSec.flatMap { $0 > 0 ? ("REM", $0, remCol, 0.20...0.25, "20–25%") : nil },
            coreSec.flatMap { $0 > 0 ? ("Esencial", $0, coreCol, 0.45...0.55, "45–55%") : nil },
            deepSec.flatMap { $0 > 0 ? ("Profundo", $0, deepCol, 0.13...0.23, "13–23%") : nil }
        ].compactMap { $0 }

        // Overnight vitals arrays (strictly real samples)
        let hrSamples = sess?.sleepHrSamples ?? []
        let hrvSamples = sess?.sleepHrvSamples ?? []
        let respSamples = sess?.sleepRespSamples ?? []
        let spo2Samples = sess?.sleepSpo2Samples ?? []
        let hasAnyOvernightVital = !hrSamples.isEmpty || !hrvSamples.isEmpty || !respSamples.isEmpty || !spo2Samples.isEmpty || d?.spo2Percent != nil || d?.respRateRpm != nil

        let defaultHkSource: String = {
            if let s = sess?.sourceName, !s.isEmpty, !s.uppercased().contains("WHOOP") { return s }
            if let hs = d?.hrvSourceDeviceLabel, !hs.isEmpty, !hs.uppercased().contains("WHOOP") { return hs }
            return "Apple Watch"
        }()
        let hrSourceRaw = sess?.sleepHrSourceLabel
            ?? ((d?.fusionProvenance?.rhrSource.uppercased().contains("WHOOP") == true) ? "WHOOP 4.0 BLE" : defaultHkSource)
        let hrvSourceRaw = sess?.sleepHrvSourceLabel
            ?? ((d?.hrvSourceDeviceLabel?.uppercased().contains("WHOOP") == true) ? (d?.hrvSourceDeviceLabel ?? "WHOOP 4.0 BLE") : defaultHkSource)
        let respSourceRaw = sess?.sleepRespSourceLabel ?? defaultHkSource
        let spo2SourceRaw = sess?.sleepSpo2SourceLabel ?? defaultHkSource
        let cleanSourceName: (String) -> String = { raw in
            raw.replacingOccurrences(of: " BLE", with: "")
        }

        let activeSamples: [TimedBiometricPoint] = switch selectedVital {
        case .fc: hrSamples
        case .vfc: hrvSamples
        case .fr: respSamples
        case .spo2: spo2Samples
        }
        let activeSourceLabel: String = switch selectedVital {
        case .fc: cleanSourceName(hrSourceRaw)
        case .vfc: cleanSourceName(hrvSourceRaw)
        case .fr: cleanSourceName(respSourceRaw)
        case .spo2: cleanSourceName(spo2SourceRaw)
        }
        let activeSourceIsWhoop = activeSourceLabel.uppercased().contains("WHOOP")
        let activeSourceIsHelio = activeSourceLabel.uppercased().contains("HELIO") || activeSourceLabel.uppercased().contains("AMAZFIT")
        let activeCurveAvg: Double? = activeSamples.isEmpty ? nil : (activeSamples.map(\.value).reduce(0, +) / Double(activeSamples.count))
        let activeCurveMedian: Double? = WhoopPhysiologyEngine.robustMedian(activeSamples.map(\.value))
        let activePrimaryValue: Double? = switch selectedVital {
        case .fc: (activeSourceIsWhoop ? d?.restingHrBpm : nil) ?? activeCurveAvg ?? d?.restingHrBpm
        case .vfc: ((activeSourceIsWhoop || activeSourceIsHelio) ? d?.hrvMs : nil) ?? activeCurveMedian ?? d?.hrvMs
        case .fr: activeCurveAvg ?? d?.respRateRpm
        case .spo2: activeCurveAvg ?? d?.spo2Percent
        }
        let activeSecondaryDetail: String? = {
            guard let primary = activePrimaryValue else { return nil }
            switch selectedVital {
            case .fc:
                guard let avg = activeCurveAvg, abs(avg - primary) >= 0.4 else { return nil }
                return "Media: \(String(format: "%.1f", locale: AppFormatters.esLocale, avg)) ppm"
            case .vfc:
                guard let med = activeCurveMedian, abs(med - primary) >= 0.4 else { return nil }
                return "Mediana: \(String(format: "%.1f", locale: AppFormatters.esLocale, med)) ms"
            case .fr, .spo2:
                return nil
            }
        }()

        let vitalAccent: Color = switch selectedVital {
        case .fc: DetailSemanticColors.hrCoral
        case .vfc: DetailSemanticColors.recoveryGreen
        case .fr: AiRedesignPalette.primaryAccent
        case .spo2: DetailSemanticColors.sleepBlue
        }

        let dateTimeSubtitle: String = {
            let dayPart = shortDayMonthNumeric(from: store.selectedDate)
            if let s = sess?.startTimeLabel, let e = sess?.endTimeLabel {
                return "\(dayPart) · \(s)–\(e)"
            }
            return sess?.startDateTimeLabel ?? store.fullDateLabel
        }()

        ZStack(alignment: .bottom) {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    // Top Bar: Circular `✕` | Right Score Pill (`95%` + Mini Ring)
                    HStack {
                        AiCircleIconButton(
                            systemName: "xmark",
                            size: 38,
                            iconSize: 14,
                            foreground: AiRedesignPalette.textPrimary,
                            action: onBack
                        )
                        .accessibilityLabel("Cerrar")

                        Spacer()

                        if let pct = sleepPct {
                            HStack(spacing: 8) {
                                Text("\(pct)%")
                                    .font(.system(size: 14.5, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundColor(AiRedesignPalette.textPrimary)
                                ZStack {
                                    Circle()
                                        .stroke(DetailSemanticColors.ringTrack, lineWidth: 3.0)
                                        .frame(width: 22, height: 22)
                                    Circle()
                                        .trim(from: 0, to: CGFloat(min(max(Double(pct) / 100.0, 0.02), 1.0)))
                                        .stroke(sleepColor, style: StrokeStyle(lineWidth: 3.0, lineCap: .round))
                                        .rotationEffect(.degrees(-90))
                                        .frame(width: 22, height: 22)
                                }
                            }
                            .padding(.horizontal, 13)
                            .frame(height: 36)
                            .background(Capsule().fill(AiRedesignPalette.card))
                            .overlay(Capsule().strokeBorder(AiRedesignPalette.cardBorder, lineWidth: 0.9))
                        }
                    }
                    .padding(.top, 6)

                    // Title + Date/Time Window Row
                    HStack(alignment: .firstTextBaseline) {
                        Text("Sueño principal")
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                        Spacer(minLength: 6)
                        Text(dateTimeSubtitle)
                            .font(ImprovingFont.caption(12.5))
                            .monospacedDigit()
                            .foregroundColor(AiRedesignPalette.textSecondary)
                            .lineLimit(1)
                    }

                    // 1. Unified Summary, Quality Bars & Provenance Card
                    if inBedMin > 0 || asleepMin > 0 || !subRatings.isEmpty || (sess?.sourceName != nil) {
                        AiSurfaceCard(cornerRadius: 22) {
                            VStack(spacing: 10) {
                                if inBedMin > 0 || asleepMin > 0 {
                                    HStack(spacing: 10) {
                                        if inBedMin > 0 {
                                            VStack(alignment: .leading, spacing: 4) {
                                                Text("Tiempo en la cama")
                                                    .font(ImprovingFont.caption(11.5))
                                                    .foregroundColor(AiRedesignPalette.textSecondary)
                                                Text("\(inBedMin / 60) h \(String(format: "%02d", inBedMin % 60)) min")
                                                    .font(.system(size: 19, weight: .bold, design: .rounded))
                                                    .monospacedDigit()
                                                    .foregroundColor(AiRedesignPalette.textPrimary)
                                                    .lineLimit(1)
                                                    .minimumScaleFactor(0.8)
                                            }
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .padding(.horizontal, 13)
                                            .padding(.vertical, 12)
                                            .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(AiRedesignPalette.nestedTile))
                                            .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))
                                        }
                                        if asleepMin > 0 {
                                            VStack(alignment: .leading, spacing: 4) {
                                                Text("Duración del sueño")
                                                    .font(ImprovingFont.caption(11.5))
                                                    .foregroundColor(AiRedesignPalette.textSecondary)
                                                Text("\(asleepMin / 60) h \(String(format: "%02d", asleepMin % 60)) min")
                                                    .font(.system(size: 19, weight: .bold, design: .rounded))
                                                    .monospacedDigit()
                                                    .foregroundColor(AiRedesignPalette.textPrimary)
                                                    .lineLimit(1)
                                                    .minimumScaleFactor(0.8)
                                            }
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .padding(.horizontal, 13)
                                            .padding(.vertical, 12)
                                            .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(AiRedesignPalette.nestedTile))
                                            .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))
                                        }
                                    }
                                }

                                if !subRatings.isEmpty {
                                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                                        ForEach(subRatings) { item in
                                            VStack(alignment: .leading, spacing: 8) {
                                                HStack(spacing: 4) {
                                                    Text(item.label)
                                                        .font(ImprovingFont.caption(12))
                                                        .foregroundColor(AiRedesignPalette.textSecondary)
                                                        .lineLimit(1)
                                                    Spacer(minLength: 2)
                                                    Text(item.ratingText)
                                                        .font(ImprovingFont.caption(12))
                                                        .fontWeight(.semibold)
                                                        .foregroundColor(item.color)
                                                        .lineLimit(1)
                                                }
                                                GeometryReader { geo in
                                                    ZStack(alignment: .leading) {
                                                        Capsule()
                                                            .fill(DetailSemanticColors.ringTrack)
                                                            .frame(height: 5.5)
                                                        Capsule()
                                                            .fill(item.color)
                                                            .frame(width: geo.size.width * CGFloat(item.fillFrac), height: 5.5)
                                                    }
                                                }
                                                .frame(height: 6)
                                            }
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 11)
                                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(AiRedesignPalette.nestedTile))
                                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))
                                        }
                                    }
                                }

                                if let source = sess?.sourceName, !source.isEmpty {
                                    let sleepIsWatch = !source.uppercased().contains("WHOOP")
                                    let whoopCardioActive = hrSourceRaw.uppercased().contains("WHOOP") || hrvSourceRaw.uppercased().contains("WHOOP")
                                    let whoopTag = cleanSourceName(hrvSourceRaw.uppercased().contains("WHOOP") ? hrvSourceRaw : hrSourceRaw)
                                    let sleepIsHelio = source.uppercased().contains("HELIO") || source.uppercased().contains("AMAZFIT")
                                    let deviceBannerText = (sleepIsWatch && whoopCardioActive)
                                        ? "Fases y vitales: \(sleepIsHelio ? "Helio Strap" : "Apple Watch") · FC y VFC: \(whoopTag)"
                                        : "Registrado con \(source)"
                                    let deviceBannerIcon = sleepIsHelio ? "waveform.path.ecg" : "applewatch"

                                    HStack(spacing: 7) {
                                        Image(systemName: deviceBannerIcon)
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundColor(whoopCardioActive ? DetailSemanticColors.recoveryGreen : AiRedesignPalette.textSecondary)
                                        Text(deviceBannerText)
                                            .font(ImprovingFont.caption(11.5))
                                            .foregroundColor(AiRedesignPalette.textSecondary)
                                            .lineLimit(2)
                                        Spacer(minLength: 0)
                                    }
                                    .padding(.top, 4)
                                }
                            }
                            .padding(14)
                        }
                    }

                    // 2. Fases de sueño Card (Interactive Hypnogram + 2x2 Typical-Range Stage Cards + Sleep Need Row)
                    if !(sess?.stages.isEmpty ?? true) || !stageCards.isEmpty {
                        AiSurfaceCard(cornerRadius: 22) {
                            VStack(alignment: .leading, spacing: 12) {
                                HStack(alignment: .firstTextBaseline) {
                                    Text("Fases de sueño")
                                        .font(.system(size: 16, weight: .bold, design: .rounded))
                                        .foregroundColor(AiRedesignPalette.textPrimary)
                                    Spacer()
                                    if totalStageSec > 0 {
                                        Text("Duración: \(formatHMS(totalStageSec))")
                                            .font(ImprovingFont.caption(12))
                                            .monospacedDigit()
                                            .foregroundColor(AiRedesignPalette.textSecondary)
                                    }
                                }

                                if let stages = sess?.stages, !stages.isEmpty,
                                   let stEp = sess?.startEpochSec, let enEp = sess?.endEpochSec, enEp > stEp {
                                    SleepHypnogramStepChart(stages: stages, startEpoch: stEp, endEpoch: enEp)
                                        .padding(.top, 10)

                                    HStack {
                                        Text(sess?.startTimeLabel ?? "")
                                            .font(ImprovingFont.caption(11))
                                            .monospacedDigit()
                                            .foregroundColor(AiRedesignPalette.textSecondary)
                                        Spacer()
                                        HStack(spacing: 5) {
                                            SleepStageTypicalRangeLegendIcon()
                                            Text("Rango típico")
                                                .font(ImprovingFont.caption(11.5))
                                                .foregroundColor(AiRedesignPalette.textSecondary)
                                        }
                                        Spacer()
                                        Text(sess?.endTimeLabel ?? "")
                                            .font(ImprovingFont.caption(11))
                                            .monospacedDigit()
                                            .foregroundColor(AiRedesignPalette.textSecondary)
                                    }
                                }

                                if !stageCards.isEmpty {
                                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                                        ForEach(stageCards, id: \.title) { card in
                                            let pctFrac = totalStageSec > 0 ? (Double(card.sec) / Double(totalStageSec)) : 0.0
                                            let pct = Int((pctFrac * 100.0).rounded())
                                            HStack(spacing: 6) {
                                                VStack(alignment: .leading, spacing: 3.5) {
                                                    Text(card.title)
                                                        .font(ImprovingFont.caption(11.5))
                                                        .foregroundColor(AiRedesignPalette.textSecondary)
                                                    Text(formatHMS(card.sec))
                                                        .font(.system(size: 16.5, weight: .bold, design: .rounded))
                                                        .monospacedDigit()
                                                        .foregroundColor(AiRedesignPalette.textPrimary)
                                                        .lineLimit(1)
                                                        .minimumScaleFactor(0.8)
                                                    Text("\(pct)% · \(card.rangeLabel)")
                                                        .font(ImprovingFont.caption(11))
                                                        .fontWeight(.medium)
                                                        .monospacedDigit()
                                                        .foregroundColor(card.color)
                                                        .lineLimit(1)
                                                        .minimumScaleFactor(0.82)
                                                }
                                                Spacer(minLength: 2)
                                                SleepStageTypicalRing(
                                                    fraction: pctFrac,
                                                    typicalRange: card.typicalRange,
                                                    color: card.color,
                                                    size: 38,
                                                    lineWidth: 4.0
                                                )
                                            }
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 11)
                                            .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(AiRedesignPalette.nestedTile))
                                            .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))
                                            .accessibilityElement(children: .combine)
                                            .accessibilityLabel("\(card.title) \(pct) por ciento, rango típico \(card.rangeLabel)")
                                        }
                                    }
                                }

                                if asleepMin > 0 {
                                    let needM = d?.sleepNeedMinutes ?? store.tonightSleepNeedBreakdown.totalMin
                                    Divider().overlay(AiRedesignPalette.divider).padding(.top, 2)
                                    Button {
                                        AppHaptics.selection()
                                        onOpenSleepNeed()
                                    } label: {
                                        HStack {
                                            Text("Necesidad sueño (noche ant.)")
                                                .font(ImprovingFont.caption(13))
                                                .foregroundColor(AiRedesignPalette.textSecondary)
                                            Spacer()
                                            Text("\(needM / 60)h \(String(format: "%02d", needM % 60))m")
                                                .font(.system(size: 14.5, weight: .bold, design: .rounded))
                                                .monospacedDigit()
                                                .foregroundColor(AiRedesignPalette.textPrimary)
                                            Image(systemName: "chevron.right")
                                                .font(.system(size: 11, weight: .semibold))
                                                .foregroundColor(AiRedesignPalette.textMuted)
                                        }
                                        .padding(.top, 2)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(16)
                        }
                    }

                    // 3. Tiempo en dormirte + Apagar luces Unified Card
                    AiSurfaceCard(cornerRadius: 22) {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(alignment: .center) {
                                Text("Tiempo en dormirte")
                                    .font(.system(size: 16, weight: .bold, design: .rounded))
                                    .foregroundColor(AiRedesignPalette.textPrimary)
                                Spacer()
                                if let src = sess?.latencySourceLabel {
                                    Text(src)
                                        .font(ImprovingFont.caption(11))
                                        .fontWeight(.medium)
                                        .foregroundColor(AiRedesignPalette.textSecondary)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 4)
                                        .background(Capsule().fill(AiRedesignPalette.nestedTile))
                                        .overlay(Capsule().strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))
                                }
                            }

                            if let lat = sess?.latencyMinutes {
                                let clampedFrac = min(max(Double(lat) / 45.0, 0.08), 0.96)
                                HStack(alignment: .firstTextBaseline) {
                                    Text("\(lat) minutos")
                                        .font(.system(size: 20, weight: .bold, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundColor(AiRedesignPalette.textPrimary)
                                    Spacer()
                                    if let loLbl = sess?.lightsOutTimeLabel, let asLbl = sess?.asleepStartTimeLabel {
                                        Text("En cama \(loLbl) → \(asLbl)")
                                            .font(ImprovingFont.caption(12))
                                            .monospacedDigit()
                                            .foregroundColor(AiRedesignPalette.textSecondary)
                                    }
                                }

                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        Capsule()
                                            .fill(DetailSemanticColors.ringTrack)
                                            .frame(height: 7)
                                        Capsule()
                                            .fill(DetailSemanticColors.sleepBlue)
                                            .frame(width: geo.size.width * CGFloat(clampedFrac), height: 7)
                                    }
                                }
                                .frame(height: 8)

                                HStack {
                                    Text("Rápido")
                                        .font(ImprovingFont.caption(12))
                                        .fontWeight(lat <= 15 ? .semibold : .regular)
                                        .foregroundColor(lat <= 15 ? AiRedesignPalette.textPrimary : AiRedesignPalette.textSecondary)
                                    Spacer()
                                    Text("Normal")
                                        .font(ImprovingFont.caption(12))
                                        .fontWeight((16...30).contains(lat) ? .semibold : .regular)
                                        .foregroundColor((16...30).contains(lat) ? AiRedesignPalette.textPrimary : AiRedesignPalette.textSecondary)
                                    Spacer()
                                    Text("Tarde")
                                        .font(ImprovingFont.caption(12))
                                        .fontWeight(lat > 30 ? .semibold : .regular)
                                        .foregroundColor(lat > 30 ? AiRedesignPalette.textPrimary : AiRedesignPalette.textSecondary)
                                }
                            }

                            lightsOutInsetRow()
                        }
                        .padding(16)
                    }

                    // 4. Overnight Vitals Card (FC / VFC / FR / SpO₂ with Interactive Chart & 4 Sensor Tiles)
                    if hasAnyOvernightVital {
                        let titleStr: String = switch selectedVital {
                        case .fc: "FC durmiendo"
                        case .vfc: "VFC durmiendo"
                        case .fr: "FR durmiendo"
                        case .spo2: "SpO₂ durmiendo"
                        }
                        let unitStr: String = switch selectedVital {
                        case .fc: "ppm"
                        case .vfc: "ms"
                        case .fr: "rpm"
                        case .spo2: "%"
                        }
                        let activeComparisonSamples: [TimedBiometricPoint] = switch selectedVital {
                        case .fc: activeSourceIsWhoop ? (sess?.watchComparisonHrSamples ?? []) : []
                        case .vfc: activeSourceIsWhoop ? (sess?.watchComparisonHrvSamples ?? []) : []
                        case .fr, .spo2: []
                        }
                        let canCompareWatch = activeSourceIsWhoop && !activeComparisonSamples.isEmpty
                        let sampleCountText: String? = {
                            guard !activeSamples.isEmpty else { return nil }
                            if activeSourceIsWhoop || (activeSourceIsHelio && activeSamples.count >= 12) {
                                return "\(activeSamples.count) lecturas · cada 5 min"
                            }
                            return "\(activeSamples.count) \(activeSamples.count == 1 ? "lectura" : "lecturas")"
                        }()
                        let shortTag: (String) -> String = { raw in
                            let u = raw.uppercased()
                            if u.contains("WHOOP") { return "WHOOP" }
                            if u.contains("HELIO") || u.contains("AMAZFIT") { return "Helio" }
                            return "Watch"
                        }
                        let vitalSwsSpans: [ClosedRange<Int64>] = (selectedVital == .vfc && store.hrvCalculationMethod == .whoop)
                            ? (sess?.stages ?? []).filter { $0.stage == .deep && $0.endEpochSec > $0.startEpochSec }.map { $0.startEpochSec...$0.endEpochSec }
                            : []

                        AiSurfaceCard(cornerRadius: 22) {
                            VStack(alignment: .leading, spacing: 12) {
                                HStack(alignment: .center, spacing: 8) {
                                    Text(titleStr)
                                        .font(.system(size: 16, weight: .bold, design: .rounded))
                                        .foregroundColor(AiRedesignPalette.textPrimary)
                                    Spacer()
                                    Text(activeSourceLabel)
                                        .font(ImprovingFont.caption(11.5))
                                        .fontWeight(.semibold)
                                        .foregroundColor(activeSourceIsWhoop ? AiRedesignPalette.emeraldPillFg : (activeSourceIsHelio ? AiRedesignPalette.bluePillFg : AiRedesignPalette.textSecondary))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 4)
                                        .background(
                                            Capsule().fill(
                                                activeSourceIsWhoop
                                                    ? AiRedesignPalette.emeraldPillBg
                                                    : (activeSourceIsHelio ? AiRedesignPalette.bluePillBg : AiRedesignPalette.nestedTile)
                                            )
                                        )
                                }

                                HStack(alignment: .firstTextBaseline, spacing: 5) {
                                    Text(activePrimaryValue.map { String(format: "%.1f", locale: AppFormatters.esLocale, $0) } ?? "--")
                                        .font(.system(size: 28, weight: .bold, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundColor(activePrimaryValue != nil ? AiRedesignPalette.textPrimary : AiRedesignPalette.textMuted)
                                    if activePrimaryValue != nil {
                                        Text(unitStr)
                                            .font(.system(size: 15, weight: .medium, design: .rounded))
                                            .foregroundColor(AiRedesignPalette.textSecondary)
                                    }
                                    Spacer(minLength: 6)
                                    if let cntStr = sampleCountText {
                                        Text(cntStr)
                                            .font(ImprovingFont.caption(11.5))
                                            .monospacedDigit()
                                            .foregroundColor(AiRedesignPalette.textSecondary)
                                            .lineLimit(1)
                                    }
                                }

                                if activeSecondaryDetail != nil || canCompareWatch {
                                    HStack(spacing: 8) {
                                        if let sec = activeSecondaryDetail {
                                            Text(sec)
                                                .font(ImprovingFont.caption(11.5))
                                                .monospacedDigit()
                                                .foregroundColor(AiRedesignPalette.textSecondary)
                                        }
                                        Spacer()
                                        if canCompareWatch {
                                            Button {
                                                AppHaptics.selection()
                                                withAnimation(.easeInOut(duration: 0.2)) {
                                                    showWatchComparisonOverlay.toggle()
                                                }
                                            } label: {
                                                HStack(spacing: 5) {
                                                    Image(systemName: showWatchComparisonOverlay ? "checkmark.circle.fill" : "applewatch")
                                                        .font(.system(size: 10.5, weight: .bold))
                                                    Text(showWatchComparisonOverlay ? "Comparando Watch (\(activeComparisonSamples.count))" : "Superponer Watch (\(activeComparisonSamples.count))")
                                                        .font(ImprovingFont.caption(11))
                                                        .fontWeight(.semibold)
                                                }
                                                .foregroundColor(showWatchComparisonOverlay ? AiRedesignPalette.bluePillFg : AiRedesignPalette.textSecondary)
                                                .padding(.horizontal, 9)
                                                .padding(.vertical, 4)
                                                .background(Capsule().fill(showWatchComparisonOverlay ? AiRedesignPalette.bluePillBg : AiRedesignPalette.nestedTile))
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }

                                OvernightVitalChart(
                                    tab: selectedVital,
                                    samples: activeSamples,
                                    comparisonSamples: (canCompareWatch && showWatchComparisonOverlay) ? activeComparisonSamples : [],
                                    primaryLegendLabel: activeSourceLabel,
                                    comparisonLegendLabel: "Apple Watch",
                                    referenceLineValue: selectedVital == .vfc ? activePrimaryValue : nil,
                                    referenceLineLabel: (selectedVital == .vfc && activePrimaryValue != nil)
                                        ? "VFC \(store.hrvCalculationMethod.displayName)"
                                        : nil,
                                    highlightSpans: vitalSwsSpans,
                                    highlightLegendLabel: vitalSwsSpans.isEmpty ? nil : "SWS (Profundo)",
                                    accentOverride: vitalAccent
                                )

                                // 4 Bottom Selector Tiles: FC | VFC | FR | SpO₂
                                HStack(spacing: 8) {
                                    vitalTabCard(.fc, icon: "heart", color: DetailSemanticColors.hrCoral, hasData: !hrSamples.isEmpty, sensorTag: shortTag(hrSourceRaw))
                                    vitalTabCard(.vfc, icon: "waveform.path.ecg.rectangle", color: DetailSemanticColors.recoveryGreen, hasData: !hrvSamples.isEmpty, sensorTag: shortTag(hrvSourceRaw))
                                    vitalTabCard(.fr, icon: "wind", color: AiRedesignPalette.primaryAccent, hasData: !respSamples.isEmpty || d?.respRateRpm != nil, sensorTag: shortTag(respSourceRaw))
                                    vitalTabCard(.spo2, icon: "drop", color: DetailSemanticColors.sleepBlue, hasData: !spo2Samples.isEmpty || d?.spo2Percent != nil, sensorTag: shortTag(spo2SourceRaw))
                                }
                                .padding(.top, 2)
                            }
                            .padding(16)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 185)
            }
            .onVerticalScrollCollapse { scrollCollapseSignal += 1 }

            if store.shouldShowEmbeddedAiMessages {
                FloatingMetricAiCoachOverlay(
                    metricKey: "sleep_session_\(store.selectedDateIso)",
                    metricTitle: "Sueño principal",
                    insight: aiInsight,
                    scrollCollapseSignal: scrollCollapseSignal,
                    leadingEmoji: "🌙"
                )
            }
        }
        .background(AiRedesignPalette.canvas.ignoresSafeArea())
        .onAppear {
            if !hrvSamples.isEmpty { selectedVital = .vfc }
            else if !hrSamples.isEmpty { selectedVital = .fc }
            else if !respSamples.isEmpty { selectedVital = .fr }
            else if !spo2Samples.isEmpty { selectedVital = .spo2 }
        }
        .task(id: "\(store.selectedDateIso)_\(store.coachAIEngine.rawValue)_\(store.hideAiMessages)") {
            guard store.shouldShowEmbeddedAiMessages else { return }
            let slNorms = WhoopPhysiologyEngine.computePersonalizedNorms(profile: store.userProfile)
            let rangeTxt = String(format: "%.1f h – %.1f h", locale: AppFormatters.esLocale, slNorms.sleepLowHours, slNorms.sleepHighHours)
            if let res = await store.fetchMetricFloatingInsight(
                metricId: "sleep_session",
                metricTitle: "Sueño principal",
                currentValueText: store.sleepDurationText,
                normalRangeText: rangeTxt,
                recoveryPct: store.dataAvailability.hasRecoveryData ? store.recoveryPercent : nil,
                strainPct: store.dataAvailability.hasStrainData ? store.strainPercent : nil,
                hrvMs: store.dataAvailability.hasHrvData ? store.hrvMs : nil,
                restingHrBpm: store.dataAvailability.hasRestingHrData ? store.restingHrBpm : nil,
                sleepDurationText: store.dataAvailability.hasSleepData ? store.sleepDurationText : nil,
                energyPct: store.dataAvailability.hasEnergyData ? store.energyPercent : nil,
                stressScore: store.dataAvailability.hasStressData ? store.stressScore : nil,
                hasData: store.dataAvailability.hasSleepData
            ) {
                aiInsight = res
            }
        }
    }

    private func lightsOutInsetRow() -> some View {
        let activeLo = store.activeLightsOutDate()
        return HStack(spacing: 12) {
            if let lo = activeLo {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Luces apagadas · \(AppFormatters.hhmm.string(from: lo))")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(AiRedesignPalette.textPrimary)
                    Text("Mañana calcularemos tu latencia exacta")
                        .font(ImprovingFont.caption(11.5))
                        .foregroundColor(AiRedesignPalette.textSecondary)
                }
                Spacer(minLength: 4)
                Button {
                    AppHaptics.selection()
                    store.cancelLightsOutSleep()
                } label: {
                    Text("Quitar")
                        .font(ImprovingFont.caption(12.5))
                        .fontWeight(.semibold)
                        .foregroundColor(AiRedesignPalette.coralAccent)
                        .padding(.horizontal, 13)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(AiRedesignPalette.coralPillBg))
                }
                .buttonStyle(.plain)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    Text("¿Te metes a dormir ahora?")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                    Text("Mide tu latencia exacta")
                        .font(ImprovingFont.caption(11.5))
                        .foregroundColor(AiRedesignPalette.textSecondary)
                }
                Spacer(minLength: 4)
                Button {
                    AppHaptics.success()
                    store.beginLightsOutSleep()
                } label: {
                    Text("Apagar luces")
                        .font(ImprovingFont.caption(12.5))
                        .fontWeight(.semibold)
                        .foregroundColor(AiRedesignPalette.primaryAccentOnSolid)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(Capsule().fill(AiRedesignPalette.primaryAccent))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(AiRedesignPalette.nestedTile))
        .overlay(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .strokeBorder(activeLo != nil ? AiRedesignPalette.primaryAccent.opacity(0.45) : AiRedesignPalette.nestedBorder, lineWidth: 0.8)
        )
    }

    private func vitalTabCard(
        _ tab: OvernightVitalTab,
        icon: String,
        color: Color,
        hasData: Bool,
        sensorTag: String
    ) -> some View {
        let active = selectedVital == tab
        return Button {
            AppHaptics.selection()
            selectedVital = tab
        } label: {
            VStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 14.5, weight: .medium))
                    .foregroundColor(active ? color : color.opacity(hasData ? 0.65 : 0.25))
                Text(tab.rawValue)
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    .foregroundColor(active ? AiRedesignPalette.textPrimary : (hasData ? AiRedesignPalette.textPrimary : AiRedesignPalette.textMuted))
                Text(hasData ? sensorTag : "—")
                    .font(ImprovingFont.caption(10))
                    .foregroundColor(active ? color : AiRedesignPalette.textSecondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(active ? color.opacity(AiRedesignPalette.isDark ? 0.14 : 0.10) : AiRedesignPalette.nestedTile)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(active ? color : AiRedesignPalette.nestedBorder, lineWidth: active ? 1.25 : 0.8)
            )
        }
        .buttonStyle(.plain)
    }
}

struct SleepNeedDetailScreen: View {
    var store: ImprovingStore
    let onBack: () -> Void
    @State private var showExactNapSheet: Bool = false

    private var wakeTimeBinding: Binding<Date> {
        Binding(
            get: {
                var comps = DateComponents()
                comps.hour = store.notificationSettings.smartAlarmHour
                comps.minute = store.notificationSettings.smartAlarmMinute
                return Calendar.current.date(from: comps) ?? Date()
            },
            set: { newDate in
                let c = Calendar.current.dateComponents([.hour, .minute], from: newDate)
                var cfg = store.notificationSettings
                cfg.smartAlarmHour = c.hour ?? 7
                cfg.smartAlarmMinute = c.minute ?? 30
                store.updateNotificationSettings(cfg, promptPermission: store.smartAlarmEnabled || cfg.bedtimeReminderEnabled)
            }
        )
    }

    var body: some View {
        let need = store.tonightSleepNeedBreakdown
        let plan = store.computedSleepPlan
        let activeMode = SleepCoachMode(rawValue: need.goalPct) ?? .peak
        let consistencyOpt = store.sleepConsistencyPct
        let todayIso = store.isoFormatter.string(from: Date())
        let currentNapMin = store.napMinutes(for: todayIso)

        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                DetailSheetHeader(title: "Planificador de Sueño y Alarma", onBack: onBack)

                sleepCoachSummaryCard(need: need, plan: plan, activeMode: activeMode, consistencyOpt: consistencyOpt)
                lightsOutBedtimeActionCard()
                napCreditSelectorCard(todayIso: todayIso, currentNapMin: currentNapMin, napCreditMin: need.napCreditMin)

                // Smart Wake Alarm Studio Card (Bevel Light-Sleep + WHOOP Sleep Goal + Apple Watch WKExtendedRuntimeSession)
                smartAlarmStudioCard(need: need, plan: plan)

                if !store.notificationSettings.smartAlarmWakeHistory.isEmpty {
                    smartAlarmHistoryCard(records: store.notificationSettings.smartAlarmWakeHistory)
                }

                // Bedtime Wind-Down Notification Card
                BevelCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Toggle(isOn: Binding(
                            get: { store.notificationSettings.bedtimeReminderEnabled },
                            set: { val in
                                var cfg = store.notificationSettings
                                cfg.bedtimeReminderEnabled = val
                                store.updateNotificationSettings(cfg, promptPermission: val)
                            }
                        )) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Aviso de hora recomendada para dormir")
                                    .font(ImprovingFont.cardTitle(15))
                                    .foregroundColor(BevelColors.textPrimary)
                                Text("Te avisa a las \(plan.notifyLabel) según tu deuda y esfuerzo de hoy")
                                    .font(ImprovingFont.caption(12))
                                    .foregroundColor(BevelColors.textSecondary)
                            }
                        }

                        if store.notificationSettings.bedtimeReminderEnabled {
                            Divider().background(BevelColors.divider)
                            HStack {
                                Text("Avisarme antes de acostarme")
                                    .font(ImprovingFont.body(13.5))
                                    .foregroundColor(BevelColors.textSecondary)
                                Spacer()
                                Picker("Antelación", selection: Binding(
                                    get: { store.notificationSettings.bedtimeLeadMinutes },
                                    set: { val in
                                        var cfg = store.notificationSettings
                                        cfg.bedtimeLeadMinutes = val
                                        store.updateNotificationSettings(cfg, promptPermission: true)
                                    }
                                )) {
                                    Text("15 min antes").tag(15)
                                    Text("30 min antes").tag(30)
                                    Text("45 min antes").tag(45)
                                }
                                .pickerStyle(.menu)
                                .tint(BevelColors.skyBlue)
                            }
                        }

                        Text(store.notificationStatusText)
                            .font(ImprovingFont.caption(11.5))
                            .foregroundColor(BevelColors.greenPrimary)
                    }
                    .padding(16)
                }
                .padding(.horizontal, 16)
            }
            .padding(.bottom, 140)
        }
        .background(BevelColors.canvas)
        .sheet(isPresented: $showExactNapSheet) {
            AddManualNapTimeSheet(
                dateIso: todayIso,
                onSave: { startEp, endEp in
                    store.addManualNapSession(startEpochSec: startEp, endEpochSec: endEp, for: todayIso)
                    showExactNapSheet = false
                },
                onClose: { showExactNapSheet = false }
            )
        }
    }

    private func planRow(_ label: String, _ val: String, _ color: Color) -> some View {
        HStack {
            Text(label).font(ImprovingFont.body(13)).foregroundColor(BevelColors.textSecondary)
            Spacer()
            Text(val).font(ImprovingFont.cardTitle(13.5)).monospacedDigit().foregroundColor(color)
        }
    }

    private func sleepCoachSummaryCard(
        need: (baseMin: Int, debtMin: Int, strainExtraMin: Int, napCreditMin: Int, goalPct: Int, totalMin: Int),
        plan: ComputedSleepNotificationPlan,
        activeMode: SleepCoachMode,
        consistencyOpt: Int?
    ) -> some View {
        BevelCard {
            VStack(alignment: .leading, spacing: 11) {
                HStack {
                    Text("PLANIFICADOR DE SUEÑO · \(activeMode.title.uppercased()) (\(activeMode.badgeText))")
                        .font(ImprovingFont.microLabel(10.5))
                        .foregroundColor(BevelColors.periwinkleStart)
                    Spacer()
                    if let cons = consistencyOpt {
                        Text("Consistencia \(cons)%")
                            .font(ImprovingFont.caption(11))
                            .fontWeight(.bold)
                            .foregroundColor(cons >= 75 ? BevelColors.greenPrimary : BevelColors.amberStart)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill((cons >= 75 ? BevelColors.greenPrimary : BevelColors.amberStart).opacity(0.14)))
                    }
                }

                Text("\(need.totalMin / 60) h \(String(format: "%02d", need.totalMin % 60)) min")
                    .font(ImprovingFont.displayLarge(32))
                    .monospacedDigit()
                    .foregroundColor(BevelColors.textPrimary)

                Text("Para despertar a las \(plan.wakeLabel) en modo \(activeMode.title) (\(activeMode.badgeText)), acuéstate hoy a las \(plan.bedtimeLabel).")
                    .font(ImprovingFont.caption(12.5))
                    .foregroundColor(BevelColors.greenPrimary)

                // WHOOP 3-Mode Target Selector (Rendir 100% / Mantener 85% / Mínimo 70%)
                HStack(spacing: 8) {
                    ForEach(SleepCoachMode.allCases) { mode in
                        let selected = activeMode == mode
                        Button {
                            AppHaptics.selection()
                            store.setSleepGoalPct(mode.rawValue)
                        } label: {
                            VStack(spacing: 2) {
                                Text(mode.title)
                                    .font(ImprovingFont.caption(12))
                                    .fontWeight(.bold)
                                Text(mode.badgeText)
                                    .font(ImprovingFont.microLabel(10))
                                    .monospacedDigit()
                            }
                            .foregroundColor(selected ? .white : BevelColors.textSecondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(selected ? BevelColors.indigoEnd : BevelColors.cardSubtle))
                        }
                        .buttonStyle(.plain)
                    }
                }

                Text(activeMode.subtitle)
                    .font(ImprovingFont.caption(11.5))
                    .foregroundColor(BevelColors.textMuted)

                Divider().background(BevelColors.divider)

                planRow("Necesidad basal fisiológica", "\(need.baseMin / 60) h \(String(format: "%02d", need.baseMin % 60)) m", BevelColors.textPrimary)
                if store.dataAvailability.hasStrainData && need.strainExtraMin > 0 {
                    planRow("+ Esfuerzo físico (\(store.strainPercent)%)", "+ 0 h \(String(format: "%02d", need.strainExtraMin)) m", BevelColors.orangeEnd)
                }
                if need.debtMin > 0 {
                    planRow("+ Deuda de sueño acumulada", "+ \(need.debtMin / 60) h \(String(format: "%02d", need.debtMin % 60)) m", BevelColors.periwinkleStart)
                }
                if need.napCreditMin > 0 {
                    planRow("− Crédito por siesta hoy", "− \(need.napCreditMin) min", BevelColors.greenPrimary)
                }
                planRow("Hora recomendada de dormir", plan.bedtimeLabel, BevelColors.skyBlue)
            }
            .padding(18)
        }
        .padding(.horizontal, 16)
    }

    private func lightsOutBedtimeActionCard() -> some View {
        let activeLo = store.activeLightsOutDate()
        return BevelCard {
            VStack(alignment: .leading, spacing: 11) {
                HStack {
                    Image(systemName: activeLo != nil ? "moon.stars.fill" : "moon.zzz.fill")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(BevelColors.periwinkleStart)
                    Text("APAGAR LUCES Y COMENZAR A DORMIR")
                        .font(ImprovingFont.microLabel(10.5))
                        .foregroundColor(BevelColors.periwinkleStart)
                    Spacer()
                    if let lo = activeLo {
                        Text(AppFormatters.hhmm.string(from: lo))
                            .font(ImprovingFont.caption(12))
                            .fontWeight(.bold)
                            .monospacedDigit()
                            .foregroundColor(.white)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(BevelColors.indigoEnd))
                    }
                }

                if let lo = activeLo {
                    Text("Hora exacta registrada (\(AppFormatters.hhmm.string(from: lo))). Mañana cruzaremos este instante con el inicio real de sueño de tu Apple Watch para calcular exactamente cuánto tardaste en dormirte.")
                        .font(ImprovingFont.caption(12))
                        .foregroundColor(BevelColors.textSecondary)

                    HStack(spacing: 8) {
                        Button {
                            AppHaptics.success()
                            store.beginLightsOutSleep()
                        } label: {
                            Label("Marcar ahora", systemImage: "clock.arrow.circlepath")
                                .font(ImprovingFont.caption(12))
                                .fontWeight(.bold)
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(BevelColors.indigoEnd))
                        }
                        .buttonStyle(.plain)

                        Button {
                            AppHaptics.selection()
                            store.cancelLightsOutSleep()
                        } label: {
                            Text("Cancelar")
                                .font(ImprovingFont.caption(12))
                                .fontWeight(.bold)
                                .foregroundColor(BevelColors.coralHigh)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 9)
                                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(BevelColors.coralHigh.opacity(0.14)))
                        }
                        .buttonStyle(.plain)
                    }
                } else {
                    Text("Pulsa al meterte en la cama (aquí o en tu Apple Watch) para registrar tu hora exacta de acostarte y medir tu latencia real de sueño.")
                        .font(ImprovingFont.caption(12))
                        .foregroundColor(BevelColors.textSecondary)

                    Button {
                        AppHaptics.success()
                        store.beginLightsOutSleep()
                    } label: {
                        Label("Apagar luces y comenzar a dormir", systemImage: "moon.zzz.fill")
                            .font(ImprovingFont.cardTitle(14))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(LinearGradient(colors: [BevelColors.periwinkleStart, BevelColors.indigoEnd], startPoint: .leading, endPoint: .trailing))
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(16)
        }
        .padding(.horizontal, 16)
    }

    private func napCreditSelectorCard(todayIso: String, currentNapMin: Int, napCreditMin: Int) -> some View {
        let presets = [0, 20, 30, 45, 60, 90]
        return BevelCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Image(systemName: "powersleep")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundColor(BevelColors.greenPrimary)
                    Text("CRÉDITO DE SIESTA HOY")
                        .font(ImprovingFont.microLabel(10.5))
                        .foregroundColor(BevelColors.greenPrimary)
                    Spacer()
                    if currentNapMin > 0 {
                        Text("−\(napCreditMin) min esta noche")
                            .font(ImprovingFont.caption(11.5))
                            .fontWeight(.bold)
                            .foregroundColor(BevelColors.greenPrimary)
                    }
                }
                Text("Registrar una siesta reduce tu necesidad de sueño nocturno y ajusta automáticamente la hora recomendada para acostarte.")
                    .font(ImprovingFont.caption(12))
                    .foregroundColor(BevelColors.textSecondary)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(presets, id: \.self) { mins in
                            let active = currentNapMin == mins
                            Button {
                                AppHaptics.selection()
                                store.logNap(minutes: mins, for: todayIso)
                            } label: {
                                Text(mins == 0 ? "Sin siesta" : "\(mins) min")
                                    .font(ImprovingFont.caption(12))
                                    .fontWeight(.semibold)
                                    .foregroundColor(active ? .white : BevelColors.textSecondary)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(Capsule().fill(active ? BevelColors.emeraldEnd : BevelColors.cardSubtle))
                            }
                            .buttonStyle(.plain)
                        }
                        Button {
                            AppHaptics.selection()
                            showExactNapSheet = true
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "clock.badge.plus").font(.system(size: 11, weight: .bold))
                                Text("Horario exacto").font(ImprovingFont.caption(12)).fontWeight(.semibold)
                            }
                            .foregroundColor(BevelColors.skyBlue)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(Capsule().fill(BevelColors.skySoftBg))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(16)
        }
        .padding(.horizontal, 16)
    }

    private func smartAlarmStudioCard(
        need: (baseMin: Int, debtMin: Int, strainExtraMin: Int, napCreditMin: Int, goalPct: Int, totalMin: Int),
        plan: ComputedSleepNotificationPlan
    ) -> some View {
        let cfg = store.notificationSettings
        let watchCfg = store.currentWatchAlarmConfig
        let armedOnWatch = store.isSmartAlarmArmedOnWatch()

        return BevelCard {
            VStack(alignment: .leading, spacing: 14) {
                // Header + Master Toggle
                Toggle(isOn: Binding(
                    get: { store.smartAlarmEnabled },
                    set: { enabled in
                        if enabled && !store.smartAlarmEnabled && store.notificationSettings.smartAlarmMode == .sleepGoal {
                            let lat = min(max(store.circadianAndLatencySnapshot.estimatedLatencyMinutes ?? 12, 5), 30)
                            let rec = store.currentWatchAlarmConfig.recommendedSleepNeedWakeTime(from: Date(), latencyMinutes: lat)
                            var next = store.notificationSettings
                            next.smartAlarmHour = rec.hour
                            next.smartAlarmMinute = rec.minute
                            store.updateNotificationSettings(next, promptPermission: false)
                        }
                        store.setSmartAlarmEnabled(enabled, promptPermission: true)
                    }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Image(systemName: "alarm.waves.left.and.right")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(BevelColors.periwinkleStart)
                            Text("Alarma Inteligente")
                                .font(ImprovingFont.cardTitle(15.5))
                                .foregroundColor(BevelColors.textPrimary)
                        }
                        Text(store.smartAlarmEnabled
                             ? "Ventana óptima \(watchCfg.windowRangeText) · \(cfg.smartAlarmMode.title)"
                             : "Despierta en sueño ligero con Apple Watch + respaldo iPhone")
                            .font(ImprovingFont.caption(12))
                            .foregroundColor(BevelColors.textSecondary)
                    }
                }

                // Honest Apple Watch Armed Status Banner
                if store.smartAlarmEnabled {
                    smartAlarmWatchStatusBanner(armedOnWatch: armedOnWatch, watchCfg: watchCfg)
                }

                Divider().background(BevelColors.divider)

                // Target wake-up time picker
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Hora límite de despertar")
                            .font(ImprovingFont.body(13.5))
                            .foregroundColor(BevelColors.textPrimary)
                        Text(watchCfg.effectiveWindowMinutes > 0
                             ? "Te despertará entre \(watchCfg.windowStartTimeText) y \(watchCfg.targetTimeText)"
                             : "Disparo exacto a las \(watchCfg.targetTimeText)")
                            .font(ImprovingFont.caption(11.5))
                            .foregroundColor(BevelColors.skyBlue)
                    }
                    Spacer()
                    DatePicker("", selection: wakeTimeBinding, displayedComponents: .hourAndMinute)
                        .labelsHidden()
                }

                // 3-Mode Selector (Bevel Light Sleep / WHOOP Sleep Goal / Exact Time)
                smartAlarmModePicker(currentMode: cfg.smartAlarmMode)

                // Live recommended wake-up time banner for "Meta / Necesidad de sueño" based on the exact moment it is being set!
                if cfg.smartAlarmMode == .sleepGoal {
                    sleepNeedRecommendedWakeBanner(watchCfg: watchCfg)
                }

                // Optimal Window Chips (watchOS 30-min WKExtendedRuntimeSession sweet spot)
                if cfg.smartAlarmMode != .exactTime {
                    smartAlarmWindowChips(currentWindow: cfg.smartAlarmWindowMinutes)
                }

                // Weekday schedule chips (empty = every day)
                smartAlarmWeekdayChips(selectedWeekdays: cfg.smartAlarmWeekdays)

                Divider().background(BevelColors.divider)

                // Progressive Haptic Profile + Snooze
                HStack {
                    Text("Vibración en Apple Watch")
                        .font(ImprovingFont.body(13))
                        .foregroundColor(BevelColors.textSecondary)
                    Spacer()
                    Picker("Vibración", selection: Binding(
                        get: { store.notificationSettings.smartAlarmHapticProfile },
                        set: { val in
                            var next = store.notificationSettings
                            next.smartAlarmHapticProfile = val
                            store.updateNotificationSettings(next, promptPermission: store.smartAlarmEnabled)
                        }
                    )) {
                        ForEach(WatchSmartAlarmHapticProfile.allCases, id: \.self) { p in
                            Text(p.title).tag(p)
                        }
                    }
                    .pickerStyle(.menu)
                    .tint(BevelColors.periwinkleStart)
                }

                HStack {
                    Text("Posponer en Watch")
                        .font(ImprovingFont.body(13))
                        .foregroundColor(BevelColors.textSecondary)
                    Spacer()
                    Picker("Posponer", selection: Binding(
                        get: { store.notificationSettings.smartAlarmSnoozeMinutes },
                        set: { val in
                            var next = store.notificationSettings
                            next.smartAlarmSnoozeMinutes = val
                            store.updateNotificationSettings(next, promptPermission: store.smartAlarmEnabled)
                        }
                    )) {
                        Text("Desactivado").tag(0)
                        Text("5 min").tag(5)
                        Text("9 min").tag(9)
                    }
                    .pickerStyle(.menu)
                    .tint(BevelColors.skyBlue)
                }

                Toggle(isOn: Binding(
                    get: { store.notificationSettings.smartAlarmBackupSoundEnabled },
                    set: { val in
                        var next = store.notificationSettings
                        next.smartAlarmBackupSoundEnabled = val
                        store.updateNotificationSettings(next, promptPermission: store.smartAlarmEnabled)
                    }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Sonido de respaldo en iPhone (24s crescendo)")
                            .font(ImprovingFont.body(13))
                            .foregroundColor(BevelColors.textPrimary)
                        Text("Solo suena a las \(plan.wakeLabel) si tu reloj o pulsera no te ha despertado antes")
                            .font(ImprovingFont.caption(11))
                            .foregroundColor(BevelColors.textMuted)
                    }
                }

                // Shortcuts / Wearable Automation Tip (adapts cleanly to Helio Strap, WHOOP or Apple Watch!)
                let tipUsesHelio = !armedOnWatch && store.helioConnected && store.notificationSettings.helioSmartAlarmEnabled
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: tipUsesHelio ? "waveform.path.ecg" : "applewatch.radiowaves.left.and.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(tipUsesHelio ? BevelColors.skyBlue : BevelColors.periwinkleStart)
                        .padding(.top, 2)
                    Text(
                        tipUsesHelio
                            ? "Con Helio Strap activa: mantén Improving en segundo plano con «Empuje de FC» encendido para detección de sueño ligero y vibración vía ANCS/BLE, con respaldo automático en tu iPhone."
                            : "Consejo: abre Improving en el Apple Watch y pulsa «Armar para dormir», o crea en Apple Atajos la automatización «Al empezar Descanso → Armar Alarma Inteligente»."
                    )
                        .font(ImprovingFont.caption(11.5))
                        .foregroundColor(BevelColors.textSecondary)
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(BevelColors.cardSubtle))
            }
            .padding(16)
        }
        .padding(.horizontal, 16)
    }

    private func smartAlarmWatchStatusBanner(armedOnWatch: Bool, watchCfg: WatchSmartAlarmConfig) -> some View {
        let helioMissingHr = !armedOnWatch && store.helioConnected && store.notificationSettings.helioSmartAlarmEnabled && store.helioTelemetry.hrServiceMissing
        let armedOnHelio = !armedOnWatch && store.helioConnected && store.notificationSettings.helioSmartAlarmEnabled && !store.helioTelemetry.hrServiceMissing
        let armedOnWhoop = !armedOnWatch && !armedOnHelio && !helioMissingHr && store.whoopConnected && store.whoopFirmwareAlarmSyncEnabled
        let tint: Color = (armedOnWatch || armedOnHelio || armedOnWhoop) ? BevelColors.greenPrimary : BevelColors.amberStart
        let iconName: String = {
            if armedOnWatch { return "checkmark.shield.fill" }
            if helioMissingHr { return "exclamationmark.triangle.fill" }
            if armedOnHelio || armedOnWhoop { return "alarm.waves.left.and.right.fill" }
            return "exclamationmark.applewatch"
        }()
        let titleText: String = {
            if armedOnWatch { return "Armada en Apple Watch ✓" }
            if helioMissingHr { return "Helio Strap sin Empuje de FC (0x180D)" }
            if armedOnHelio { return "Alarma inteligente lista en Helio Strap ✓" }
            if armedOnWhoop { return "Alarma sincronizada en WHOOP ✓" }
            return "Pendiente de armar en Apple Watch"
        }()
        let subtitleText: String = {
            if armedOnWatch {
                return "Sesión de fase ligera lista (\(watchCfg.windowRangeText)). Respaldo iPhone activo a las \(watchCfg.targetTimeText)."
            }
            if helioMissingHr {
                return "Activa «Empuje de FC» en Zepp para sueño ligero en vivo. Mientras tanto, el respaldo iPhone sonará a las \(watchCfg.targetTimeText)."
            }
            if armedOnHelio {
                return "Monitorizando sueño ligero por FC BLE (\(watchCfg.windowRangeText)) con vibración vía \(store.helioTelemetry.supportsDirectBleAlert ? "BLE 0x1802 + ANCS" : "ANCS Zepp")."
            }
            if armedOnWhoop {
                return "Alarma háptica en muñeca programada a las \(watchCfg.targetTimeText)."
            }
            return "Configuración enviada al Watch (\(watchCfg.windowRangeText)). Pulsa «Apagar luces y dormir» en el reloj al acostarte."
        }()
        return HStack(spacing: 10) {
            Image(systemName: iconName)
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(titleText)
                    .font(ImprovingFont.caption(12.5))
                    .fontWeight(.bold)
                    .foregroundColor(tint)
                Text(subtitleText)
                    .font(ImprovingFont.caption(11))
                    .foregroundColor(BevelColors.textSecondary)
            }
            Spacer(minLength: 4)
            Button {
                AppHaptics.selection()
                store.pushWatchSnapshotNow(force: true)
            } label: {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(tint)
                    .padding(7)
                    .background(Circle().fill(tint.opacity(0.15)))
            }
            .buttonStyle(.plain)
        }
        .padding(11)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(tint.opacity(0.11)))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(tint.opacity(0.28), lineWidth: 1))
    }

    private func smartAlarmModePicker(currentMode: WatchSmartAlarmMode) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("MODO DE DESPERTAR")
                .font(ImprovingFont.microLabel(10))
                .foregroundColor(BevelColors.textMuted)
            HStack(spacing: 8) {
                ForEach(WatchSmartAlarmMode.allCases, id: \.self) { mode in
                    let selected = currentMode == mode
                    Button {
                        AppHaptics.selection()
                        var next = store.notificationSettings
                        next.smartAlarmMode = mode
                        if mode != .exactTime && next.smartAlarmWindowMinutes == 0 {
                            next.smartAlarmWindowMinutes = 20
                        }
                        if mode == .sleepGoal {
                            let lat = min(max(store.circadianAndLatencySnapshot.estimatedLatencyMinutes ?? 12, 5), 30)
                            let previewCfg = next.toWatchConfig(
                                enabled: true,
                                sleepNeedMinutes: store.tonightSleepNeedBreakdown.totalMin
                            )
                            let rec = previewCfg.recommendedSleepNeedWakeTime(from: Date(), latencyMinutes: lat)
                            next.smartAlarmHour = rec.hour
                            next.smartAlarmMinute = rec.minute
                        }
                        store.updateNotificationSettings(next, promptPermission: store.smartAlarmEnabled)
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: mode.sfSymbol)
                                .font(.system(size: 12, weight: .semibold))
                            Text(mode.shortTitle)
                                .font(ImprovingFont.caption(11.5))
                                .fontWeight(.bold)
                        }
                        .foregroundColor(selected ? .white : BevelColors.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(selected ? BevelColors.indigoEnd : BevelColors.cardSubtle))
                    }
                    .buttonStyle(.plain)
                }
            }
            Text(currentMode.subtitle)
                .font(ImprovingFont.caption(11.5))
                .foregroundColor(BevelColors.textMuted)
        }
    }

    private func sleepNeedRecommendedWakeBanner(watchCfg: WatchSmartAlarmConfig) -> some View {
        let lat = min(max(store.circadianAndLatencySnapshot.estimatedLatencyMinutes ?? 12, 5), 30)
        return TimelineView(.periodic(from: .now, by: 30)) { ctx in
            let rec = watchCfg.recommendedSleepNeedWakeTime(from: ctx.date, latencyMinutes: lat)
            let isMatching = (store.notificationSettings.smartAlarmHour == rec.hour && store.notificationSettings.smartAlarmMinute == rec.minute)
            HStack(spacing: 10) {
                Image(systemName: "sparkles")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(BevelColors.periwinkleStart)

                VStack(alignment: .leading, spacing: 2) {
                    Text("Despertar recomendado ahora (\(rec.nowText)): \(rec.timeText)")
                        .font(ImprovingFont.caption(12.5))
                        .fontWeight(.bold)
                        .monospacedDigit()
                        .foregroundColor(BevelColors.textPrimary)
                    Text("Necesidad \(watchCfg.sleepNeedFormattedText) + \(lat) min para dormir · Ventana \(rec.windowRangeText)")
                        .font(ImprovingFont.caption(11))
                        .monospacedDigit()
                        .foregroundColor(BevelColors.textSecondary)
                }

                Spacer(minLength: 4)

                Button {
                    AppHaptics.selection()
                    var next = store.notificationSettings
                    next.smartAlarmHour = rec.hour
                    next.smartAlarmMinute = rec.minute
                    store.updateNotificationSettings(next, promptPermission: store.smartAlarmEnabled)
                } label: {
                    Text(isMatching ? "Aplicada ✓" : "Usar \(rec.timeText)")
                        .font(ImprovingFont.caption(11.5))
                        .fontWeight(.bold)
                        .monospacedDigit()
                        .foregroundColor(isMatching ? BevelColors.greenPrimary : .white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            Capsule().fill(isMatching ? BevelColors.greenPrimary.opacity(0.16) : BevelColors.indigoEnd)
                        )
                }
                .buttonStyle(.plain)
            }
            .padding(11)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(BevelColors.periwinkleStart.opacity(0.10)))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(BevelColors.periwinkleStart.opacity(0.28), lineWidth: 1))
        }
    }

    private func smartAlarmWindowChips(currentWindow: Int) -> some View {
        let options = [10, 15, 20, 30]
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("VENTANA ÓPTIMA DE SUEÑO LIGERO")
                    .font(ImprovingFont.microLabel(10))
                    .foregroundColor(BevelColors.textMuted)
                Spacer()
                Text("Máx. 30 min (watchOS)")
                    .font(ImprovingFont.microLabel(9.5))
                    .foregroundColor(BevelColors.textMuted)
            }
            HStack(spacing: 8) {
                ForEach(options, id: \.self) { mins in
                    let active = currentWindow == mins
                    Button {
                        AppHaptics.selection()
                        var next = store.notificationSettings
                        next.smartAlarmWindowMinutes = mins
                        store.updateNotificationSettings(next, promptPermission: store.smartAlarmEnabled)
                    } label: {
                        Text("\(mins) min")
                            .font(ImprovingFont.caption(12))
                            .fontWeight(.bold)
                            .foregroundColor(active ? .white : BevelColors.textSecondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .background(Capsule().fill(active ? BevelColors.skyBlue : BevelColors.cardSubtle))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func smartAlarmWeekdayChips(selectedWeekdays: [Int]) -> some View {
        // Spanish week order Mon(2)..Sun(1)
        let days: [(id: Int, label: String)] = [
            (2, "L"), (3, "M"), (4, "X"), (5, "J"), (6, "V"), (7, "S"), (1, "D")
        ]
        let activeSet = Set(selectedWeekdays)
        let summaryLabel: String = {
            if activeSet.isEmpty || activeSet.count == 7 { return "Todos los días" }
            if activeSet == Set([2, 3, 4, 5, 6]) { return "Lunes a viernes" }
            if activeSet == Set([7, 1]) { return "Fines de semana" }
            return days.filter { activeSet.contains($0.id) }.map(\.label).joined(separator: " · ")
        }()

        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("REPETICIÓN")
                    .font(ImprovingFont.microLabel(10))
                    .foregroundColor(BevelColors.textMuted)
                Spacer()
                Text(summaryLabel)
                    .font(ImprovingFont.caption(11.5))
                    .fontWeight(.semibold)
                    .foregroundColor(BevelColors.textSecondary)
            }
            HStack(spacing: 6) {
                ForEach(days, id: \.id) { d in
                    let isOn = activeSet.isEmpty || activeSet.contains(d.id)
                    Button {
                        AppHaptics.selection()
                        var nextSet = activeSet.isEmpty ? Set(days.map(\.id)) : activeSet
                        if nextSet.contains(d.id) {
                            nextSet.remove(d.id)
                        } else {
                            nextSet.insert(d.id)
                        }
                        var next = store.notificationSettings
                        next.smartAlarmWeekdays = (nextSet.isEmpty || nextSet.count == 7) ? [] : Array(nextSet).sorted()
                        store.updateNotificationSettings(next, promptPermission: store.smartAlarmEnabled)
                    } label: {
                        Text(d.label)
                            .font(ImprovingFont.caption(12))
                            .fontWeight(.bold)
                            .foregroundColor(isOn ? .white : BevelColors.textMuted)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .background(Circle().fill(isOn ? BevelColors.periwinkleStart : BevelColors.cardSubtle))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func smartAlarmHistoryCard(records: [WatchSmartAlarmWakeRecord]) -> some View {
        let recent = Array(records.prefix(5))
        let avgEarly: Int = {
            let early = records.prefix(14).map(\.minutesBeforeDeadline)
            guard !early.isEmpty else { return 0 }
            return Int((Double(early.reduce(0, +)) / Double(early.count)).rounded())
        }()

        return BevelCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("HISTORIAL DE DESPERTARES INTELIGENTES")
                        .font(ImprovingFont.microLabel(10))
                        .foregroundColor(BevelColors.periwinkleStart)
                    Spacer()
                    if avgEarly > 0 {
                        Text("Media −\(avgEarly) min")
                            .font(ImprovingFont.caption(11))
                            .fontWeight(.bold)
                            .foregroundColor(BevelColors.greenPrimary)
                    }
                }
                ForEach(recent) { rec in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(rec.dateIso) · \(AppFormatters.hhmm.string(from: rec.actualWakeDate))")
                                .font(ImprovingFont.body(13))
                                .fontWeight(.semibold)
                                .foregroundColor(BevelColors.textPrimary)
                                .monospacedDigit()
                            Text(rec.reason.label)
                                .font(ImprovingFont.caption(11))
                                .foregroundColor(BevelColors.textSecondary)
                        }
                        Spacer()
                        Text(rec.minutesBeforeDeadline > 0 ? "−\(rec.minutesBeforeDeadline)m" : "Límite")
                            .font(ImprovingFont.caption(11.5))
                            .fontWeight(.bold)
                            .foregroundColor(rec.minutesBeforeDeadline > 0 ? BevelColors.greenPrimary : BevelColors.textMuted)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Capsule().fill((rec.minutesBeforeDeadline > 0 ? BevelColors.greenPrimary : BevelColors.textMuted).opacity(0.14)))
                    }
                }
            }
            .padding(16)
        }
        .padding(.horizontal, 16)
    }
}

// MARK: - Sleep Onset Latency & Circadian Midpoint Alignment Card (Apartado 1.7)

struct CircadianAndSleepLatencyCard: View {
    var store: ImprovingStore

    var body: some View {
        let snap = store.circadianAndLatencySnapshot

        BevelCard(cornerRadius: 20) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Image(systemName: "compass.drawing")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(BevelColors.periwinkleStart)
                    Text("LATENCIA Y ALINEACIÓN CIRCADIANA")
                        .font(ImprovingFont.microLabel(10))
                        .foregroundColor(BevelColors.textMuted)
                    Spacer()
                    if let align = snap.alignmentPct {
                        Text("\(align)% alineado")
                            .font(ImprovingFont.caption(11))
                            .fontWeight(.bold)
                            .monospacedDigit()
                            .foregroundColor(align >= 78 ? BevelColors.greenPrimary : BevelColors.amberStart)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill((align >= 78 ? BevelColors.greenPrimary : BevelColors.amberStart).opacity(0.14)))
                    }
                }

                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Latencia de sueño")
                            .font(ImprovingFont.caption(11))
                            .foregroundColor(BevelColors.textMuted)
                        Text(snap.estimatedLatencyMinutes.map { "\($0) min" } ?? "--")
                            .font(ImprovingFont.cardTitle(16))
                            .monospacedDigit()
                            .foregroundColor(BevelColors.textPrimary)
                        Text(snap.latencyStatus)
                            .font(ImprovingFont.caption(11))
                            .foregroundColor(BevelColors.textSecondary)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("Punto medio nocturno")
                            .font(ImprovingFont.caption(11))
                            .foregroundColor(BevelColors.textMuted)
                        Text(snap.lastNightMidpointLabel ?? "--:--")
                            .font(ImprovingFont.cardTitle(16))
                            .monospacedDigit()
                            .foregroundColor(BevelColors.textPrimary)
                        Text(snap.typicalMidpointLabel.map { "Habitual: \($0)" } ?? "Calibrando base")
                            .font(ImprovingFont.caption(11))
                            .foregroundColor(BevelColors.textSecondary)
                    }
                }

                Text(snap.summaryText)
                    .font(ImprovingFont.caption(11.5))
                    .foregroundColor(BevelColors.textMuted)
            }
            .padding(16)
        }
    }
}

// MARK: - M1: Pending Nap Confirmation Banner & Nap Edit / Manual Time Sheets

struct PendingNapConfirmationCard: View {
    let nap: NapSessionRecord
    let onConfirm: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        BevelCard(cornerRadius: 20) {
            VStack(alignment: .leading, spacing: 11) {
                HStack(alignment: .top, spacing: 11) {
                    Image(systemName: "powersleep")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(BevelColors.periwinkleStart)
                        .frame(width: 38, height: 38)
                        .background(Circle().fill(BevelColors.indigoSoftBg))

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text("SIESTA DETECTADA")
                                .font(ImprovingFont.microLabel(10))
                                .foregroundColor(BevelColors.periwinkleStart)
                            Text(nap.source.displayBadge)
                                .font(ImprovingFont.microLabel(9))
                                .foregroundColor(BevelColors.skyBlue)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(BevelColors.skySoftBg))
                        }
                        Text("¿Echaste una siesta de \(nap.timeRangeLabel()) (\(nap.durationMinutes) min)?")
                            .font(ImprovingFont.cardTitle(14))
                            .foregroundColor(BevelColors.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                        let hrTxt = nap.avgHrBpm.map { "FC media \(Int($0.rounded())) ppm · " } ?? ""
                        Text("\(hrTxt)+\(nap.estimatedEnergyRechargePct)% Batería · −\(nap.sleepCreditMinutes) min sueño esta noche")
                            .font(ImprovingFont.caption(11.5))
                            .foregroundColor(BevelColors.textSecondary)
                    }
                    Spacer(minLength: 0)
                }

                HStack(spacing: 10) {
                    Button(action: onConfirm) {
                        HStack(spacing: 5) {
                            Image(systemName: "checkmark.circle.fill").font(.system(size: 13))
                            Text("Confirmar siesta")
                                .font(ImprovingFont.caption(12.5))
                                .fontWeight(.bold)
                        }
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(Capsule().fill(BevelColors.emeraldEnd))
                    }
                    .buttonStyle(.plain)

                    Button(action: onDismiss) {
                        Text("No era siesta")
                            .font(ImprovingFont.caption(12.5))
                            .fontWeight(.semibold)
                            .foregroundColor(BevelColors.textSecondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .background(Capsule().fill(BevelColors.cardSubtle))
                            .overlay(Capsule().strokeBorder(BevelColors.cardBorder, lineWidth: 0.7))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(14)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(BevelColors.periwinkleStart.opacity(0.32), lineWidth: 0.9)
        )
    }
}

struct NapEditModalSheet: View {
    let nap: NapSessionRecord
    let onSave: (Int64, Int64) -> Void
    let onDelete: () -> Void
    let onClose: () -> Void

    @State private var startDate: Date
    @State private var endDate: Date

    init(nap: NapSessionRecord, onSave: @escaping (Int64, Int64) -> Void, onDelete: @escaping () -> Void, onClose: @escaping () -> Void) {
        self.nap = nap
        self.onSave = onSave
        self.onDelete = onDelete
        self.onClose = onClose
        _startDate = State(initialValue: Date(timeIntervalSince1970: TimeInterval(nap.startEpochSec)))
        _endDate = State(initialValue: Date(timeIntervalSince1970: TimeInterval(nap.endEpochSec)))
    }

    private var durationMinutes: Int {
        max(Int((endDate.timeIntervalSince(startDate) / 60.0).rounded()), 0)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Horario de la siesta") {
                    DatePicker("Inicio", selection: $startDate, displayedComponents: .hourAndMinute)
                    DatePicker("Fin", selection: $endDate, displayedComponents: .hourAndMinute)
                    HStack {
                        Text("Duración")
                        Spacer()
                        Text("\(durationMinutes) min")
                            .monospacedDigit()
                            .foregroundColor(durationMinutes >= 10 && durationMinutes <= 180 ? BevelColors.greenPrimary : BevelColors.coralHigh)
                    }
                }
                Section {
                    Button(role: .destructive) {
                        onDelete()
                    } label: {
                        HStack {
                            Spacer()
                            Label("No era siesta (eliminar)", systemImage: "trash")
                            Spacer()
                        }
                    }
                }
            }
            .navigationTitle("Editar siesta")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancelar", action: onClose)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Guardar") {
                        onSave(Int64(startDate.timeIntervalSince1970), Int64(endDate.timeIntervalSince1970))
                    }
                    .fontWeight(.bold)
                    .disabled(durationMinutes < 10 || durationMinutes > 180)
                }
            }
        }
        .presentationDetents([.medium])
    }
}

struct AddManualNapTimeSheet: View {
    let dateIso: String
    let onSave: (Int64, Int64) -> Void
    let onClose: () -> Void

    @State private var startDate: Date
    @State private var endDate: Date

    init(dateIso: String, onSave: @escaping (Int64, Int64) -> Void, onClose: @escaping () -> Void) {
        self.dateIso = dateIso
        self.onSave = onSave
        self.onClose = onClose
        let cal = Calendar.current
        let base = AppFormatters.parseIsoDay(dateIso, calendar: cal) ?? Date()
        let start = cal.date(bySettingHour: 15, minute: 0, second: 0, of: base) ?? base
        let end = cal.date(byAdding: .minute, value: 30, to: start) ?? start.addingTimeInterval(1800)
        _startDate = State(initialValue: start)
        _endDate = State(initialValue: end)
    }

    private var durationMinutes: Int {
        max(Int((endDate.timeIntervalSince(startDate) / 60.0).rounded()), 0)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Registrar siesta con horario exacto") {
                    DatePicker("Hora de inicio", selection: $startDate, displayedComponents: .hourAndMinute)
                    DatePicker("Hora de fin", selection: $endDate, displayedComponents: .hourAndMinute)
                    HStack {
                        Text("Duración")
                        Spacer()
                        Text("\(durationMinutes) min")
                            .monospacedDigit()
                            .foregroundColor(durationMinutes >= 10 && durationMinutes <= 180 ? BevelColors.greenPrimary : BevelColors.coralHigh)
                    }
                }
            }
            .navigationTitle("Añadir siesta")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancelar", action: onClose)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Añadir") {
                        onSave(Int64(startDate.timeIntervalSince1970), Int64(endDate.timeIntervalSince1970))
                    }
                    .fontWeight(.bold)
                    .disabled(durationMinutes < 10 || durationMinutes > 180)
                }
            }
        }
        .presentationDetents([.medium])
    }
}
