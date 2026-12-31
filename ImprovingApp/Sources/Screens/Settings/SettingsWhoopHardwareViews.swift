import SwiftUI
import UIKit
import UniformTypeIdentifiers
import AppleWatchReader
import WhoopBLE

struct WhoopDualSensorHubCard: View {
    var store: ImprovingStore
    @State private var diagnosticCopied = false
    @State private var showFusionAudit = false
    @State private var showOpticalPpgSheet = false
    @State private var showVagalResonanceSheet = false
    @State private var showOrthostaticSheet = false
    @State private var showCardioCoachSheet = false
    @State private var showHapticPatternsExpanded = false
    @State private var showRenameSheet = false
    @State private var renameDraft = ""
    @State private var showRenameConfirmAlert = false

    private struct FusionMatrixRow: Identifiable {
        var id: String { title }
        let title: String
        let source: String
        let accent: Color
    }

    private var fusionMatrixRows: [FusionMatrixRow] {
        let label = store.preferredWhoopModel == .whoop5mg ? "WHOOP 5.0" : "WHOOP 4.0"
        let hasHelioSecondary = store.currentSensorWearSnapshot.watchStatus != .worn
            && (store.helioConnected || store.helioHasSavedStrap || store.latestHelioHealthKitSyncDate != nil)
        let secondary = hasHelioSecondary ? "Helio Strap" : "Apple Watch"
        let secondaryShort = hasHelioSecondary ? "Helio" : "Watch"
        switch store.dualSensorFusionMode {
        case .autoBestOfBoth:
            return [
                FusionMatrixRow(title: "VFC RMSSD y FCR", source: "\(label) blindado 100 %", accent: BevelColors.emeraldEnd),
                FusionMatrixRow(title: "Fases y duración sueño", source: "\(secondary) (respaldo \(label))", accent: BevelColors.periwinkleStart),
                FusionMatrixRow(title: "Estrés y Batería 24/7", source: "\(label) + \(secondaryShort) sin huecos", accent: BevelColors.skyBlue),
                FusionMatrixRow(title: "GPS, VO₂ y Constantes", source: "\(secondary) + Salud", accent: BevelColors.amberStart)
            ]
        case .whoopPrimary:
            return [
                FusionMatrixRow(title: "VFC RMSSD y FCR", source: "\(label) blindado 100 %", accent: BevelColors.emeraldEnd),
                FusionMatrixRow(title: "Sueño y Recuperación", source: "\(label) 100 % estable", accent: BevelColors.periwinkleStart),
                FusionMatrixRow(title: "Estrés y Batería 24/7", source: "\(label) prioridad 24/7", accent: BevelColors.skyBlue),
                FusionMatrixRow(title: "SpO₂, Temp, GPS y Pasos", source: "\(secondary) complemento", accent: BevelColors.amberStart)
            ]
        case .appleWatchPrimary:
            return [
                FusionMatrixRow(title: "VFC RMSSD y FCR", source: "\(secondary) (respaldo \(label))", accent: BevelColors.periwinkleStart),
                FusionMatrixRow(title: "Fases de sueño", source: "\(secondary) (respaldo \(label))", accent: BevelColors.periwinkleStart),
                FusionMatrixRow(title: "Huecos sin \(secondaryShort)", source: "\(label) rellena carga/noches", accent: BevelColors.skyBlue),
                FusionMatrixRow(title: "GPS, VO₂ y Fuerza", source: "\(secondary) principal", accent: BevelColors.amberStart)
            ]
        }
    }

    var body: some View {
        BevelCard {
            VStack(alignment: .leading, spacing: 13) {
                WhoopBleStatusHeaderRow(
                    store: store,
                    telemetry: store.liveBleTelemetry
                )
                WhoopOffloadProgressCard(
                    telemetry: store.liveBleTelemetry,
                    compact: false
                )
                modelPickerRow

                if store.whoopConnected {
                    WhoopBleConnectedRowView(
                        telemetry: store.liveBleTelemetry,
                        onBuzz: {
                            AppHaptics.lightImpact()
                            store.sendWhoopHapticTest()
                        },
                        onDisconnect: { store.disconnectWhoop() }
                    )
                }

                Divider().background(BevelColors.divider)
                fusionModeSection
                hardwareTogglesSection

                if let pairingHint = store.liveBleTelemetry.pairingGuideHint, !store.whoopConnected {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(alignment: .top, spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 13))
                                .foregroundColor(BevelColors.coralHigh)
                                .padding(.top, 1)
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Enlace BLE interrumpido")
                                    .font(ImprovingFont.caption(12))
                                    .fontWeight(.semibold)
                                    .foregroundColor(BevelColors.textPrimary)
                                Text(pairingHint)
                                    .font(ImprovingFont.caption(11))
                                    .foregroundColor(BevelColors.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                                if let reason = store.liveBleTelemetry.lastDisconnectReason, !reason.isEmpty {
                                    Text("Última desconexión: \(reason)")
                                        .font(ImprovingFont.caption(10))
                                        .foregroundColor(BevelColors.textMuted)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                        Button {
                            AppHaptics.lightImpact()
                            store.retryWhoopConnectionAfterPairingIssue()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "arrow.clockwise.circle.fill")
                                Text("Reintentar conexión")
                            }
                            .font(ImprovingFont.caption(11.5))
                            .fontWeight(.semibold)
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(BevelColors.coralHigh))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(10)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(BevelColors.coralHigh.opacity(0.08))
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .stroke(BevelColors.coralHigh.opacity(0.28), lineWidth: 1)
                            )
                    )
                }

                if !store.whoopConnected && !store.whoopHasSavedStrap {
                    pairingTipBox
                }

                WhoopBleLogsIsolatedBox(telemetry: store.liveBleTelemetry)
            }
            .padding(16)
        }
        .sheet(isPresented: $showOpticalPpgSheet) {
            WhoopOpticalPpgMonitorSheet(store: store, telemetry: store.liveBleTelemetry)
        }
        .sheet(isPresented: $showVagalResonanceSheet) {
            VagalResonanceBiofeedbackSheet(store: store, bio: store.liveBiofeedback, telemetry: store.liveBleTelemetry)
        }
        .sheet(isPresented: $showOrthostaticSheet) {
            OrthostaticTestSheet(store: store, bio: store.liveBiofeedback, telemetry: store.liveBleTelemetry)
        }
        .sheet(isPresented: $showCardioCoachSheet) {
            CardioZoneHapticCoachSheet(store: store, bio: store.liveBiofeedback, telemetry: store.liveBleTelemetry)
        }
        .sheet(isPresented: $showRenameSheet) {
            WhoopRenameStrapSheet(
                currentName: store.whoopDeviceName,
                draft: $renameDraft,
                showConfirmAlert: $showRenameConfirmAlert,
                onConfirmRename: { newName in
                    _ = store.renameWhoopStrap(newName)
                    showRenameSheet = false
                }
            )
            .presentationDetents([.medium])
        }
    }

    private var modelPickerRow: some View {
        HStack(spacing: 6) {
            ForEach(WhoopModel.allCases) { model in
                let active = store.preferredWhoopModel == model
                Button {
                    AppHaptics.selection()
                    store.setPreferredWhoopModel(model)
                } label: {
                    Text(model.displayName)
                        .font(ImprovingFont.caption(11.5))
                        .fontWeight(.semibold)
                        .foregroundColor(active ? .white : BevelColors.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(active ? BevelColors.indigoEnd : BevelColors.cardSubtle)
                        )
                }
                .buttonStyle(.plain)
                .disabled(store.whoopConnected)
            }
        }
    }

    private var fusionModeSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "arrow.triangle.merge")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(BevelColors.emeraldEnd)
                Text("FUSIÓN DUAL DE SENSORES")
                    .font(ImprovingFont.microLabel(10.5))
                    .foregroundColor(BevelColors.textMuted)
                Spacer()
                if let activeFusion = store.currentDaySummary?.dualSensorFusionLabel {
                    Text(activeFusion)
                        .font(ImprovingFont.microLabel(9.5))
                        .foregroundColor(BevelColors.emeraldEnd)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(BevelColors.greenSoftBg))
                }
            }

            HStack(spacing: 6) {
                ForEach(DualSensorFusionMode.allCases) { mode in
                    let active = store.dualSensorFusionMode == mode
                    Button {
                        AppHaptics.selection()
                        store.setDualSensorFusionMode(mode)
                    } label: {
                        VStack(spacing: 2) {
                            Text(mode.displayName)
                                .font(ImprovingFont.caption(12))
                                .fontWeight(.bold)
                                .foregroundColor(active ? .white : BevelColors.textPrimary)
                            Text(mode.shortBadge)
                                .font(ImprovingFont.microLabel(8.5))
                                .foregroundColor(active ? .white.opacity(0.85) : BevelColors.textMuted)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .padding(.horizontal, 4)
                        .background(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(active ? BevelColors.emeraldEnd : BevelColors.cardSubtle)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .strokeBorder(active ? BevelColors.greenPrimary : BevelColors.cardBorder, lineWidth: 0.8)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            Text(store.dualSensorFusionMode.explanation)
                .font(ImprovingFont.caption(11))
                .foregroundColor(BevelColors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 7) {
                Toggle(isOn: Binding(
                    get: { store.autoSensorModeSwitchingEnabled },
                    set: { store.setAutoSensorModeSwitching($0) }
                )) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Cambio automático al quitar dispositivo")
                            .font(ImprovingFont.caption(12.5))
                            .fontWeight(.semibold)
                            .foregroundColor(BevelColors.textPrimary)
                        Text("Si te quitas el Apple Watch pasa a Solo WHOOP y al llevar ambos vuelve a Fusión Dual.")
                            .font(ImprovingFont.caption(10.5))
                            .foregroundColor(BevelColors.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .tint(BevelColors.emeraldEnd)

                HStack(spacing: 6) {
                    wearStatusPill(
                        icon: "applewatch",
                        label: "Watch: \(store.currentSensorWearSnapshot.watchStatus.displayLabel)",
                        status: store.currentSensorWearSnapshot.watchStatus
                    )
                    wearStatusPill(
                        icon: "waveform.path.ecg",
                        label: "WHOOP: \(store.currentSensorWearSnapshot.whoopStatus.feminineLabel)",
                        status: store.currentSensorWearSnapshot.whoopStatus
                    )
                }

                if store.autoSensorModeSwitchingEnabled {
                    Text(store.currentSensorWearSnapshot.reason)
                        .font(ImprovingFont.caption(10.5))
                        .foregroundColor(BevelColors.textMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(BevelColors.cardSubtle))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(BevelColors.cardBorder, lineWidth: 0.6))

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                ForEach(fusionMatrixRows) { row in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(row.title)
                            .font(ImprovingFont.microLabel(9))
                            .foregroundColor(BevelColors.textMuted)
                        Text(row.source)
                            .font(ImprovingFont.caption(10.5))
                            .fontWeight(.semibold)
                            .foregroundColor(row.accent)
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 7)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(BevelColors.cardSubtle))
                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(BevelColors.cardBorder, lineWidth: 0.6))
                }
            }

            if let conc = store.currentDaySummary?.dualSensorConcordanceLabel, !conc.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.system(size: 11))
                        .foregroundColor(BevelColors.emeraldEnd)
                    Text(conc)
                        .font(ImprovingFont.caption(10.5))
                        .foregroundColor(BevelColors.textSecondary)
                        .lineLimit(2)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(BevelColors.greenSoftBg))
            }

            if let prov = store.currentDaySummary?.fusionProvenance {
                DisclosureGroup(isExpanded: $showFusionAudit) {
                    VStack(alignment: .leading, spacing: 7) {
                        fusionAuditRow("Sueño", source: prov.sleepSource, detail: fusionSleepDetail(prov))
                        fusionAuditRow("VFC", source: prov.hrvSource, detail: fusionHrvDetail(prov))
                        if let lvlDesc = prov.hrvCascadeDescription {
                            Text(lvlDesc)
                                .font(ImprovingFont.caption(10))
                                .foregroundColor(BevelColors.emeraldEnd)
                        }
                        if let lockSummary = prov.morningLockSummary {
                            let isFinal = prov.morningLockFinal == true
                            HStack(spacing: 6) {
                                Image(systemName: isFinal ? "lock.fill" : "clock.arrow.circlepath")
                                    .font(.system(size: 10.5, weight: .bold))
                                    .foregroundColor(isFinal ? BevelColors.emeraldEnd : BevelColors.amberStart)
                                Text(lockSummary)
                                    .font(ImprovingFont.caption(10.5))
                                    .fontWeight(.semibold)
                                    .foregroundColor(isFinal ? BevelColors.emeraldEnd : BevelColors.amberStart)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 8).fill(isFinal ? BevelColors.greenSoftBg : BevelColors.amberSoftBg))
                        }
                        fusionAuditRow("FC reposo", source: prov.rhrSource, detail: fusionRhrDetail(prov))
                        fusionAuditRow("Recuperación", source: prov.recoverySource, detail: prov.whoopNightCoveragePct.map { "Cobertura WHOOP \($0)% (\(prov.whoopOvernightRrBins) bin R-R)" })
                        fusionAuditRow("Constantes", source: prov.vitalsSource, detail: nil)
                        fusionAuditRow("Estrés 24/7", source: prov.stressSource, detail: nil)

                        if let auditEvents = store.currentDaySummary?.hrvAuditEvents, !auditEvents.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("TRAZABILIDAD VFC DE HOY")
                                    .font(ImprovingFont.microLabel(9))
                                    .foregroundColor(BevelColors.textMuted)
                                ForEach(auditEvents) { ev in
                                    let hhmm = AppFormatters.hhmmString(from: Date(timeIntervalSince1970: ev.timestampEpoch))
                                    let nextStr = String(format: "%.1f", locale: Locale(identifier: "es_ES"), ev.newHrvMs)
                                    let valStr: String = {
                                        if let prev = ev.previousHrvMs {
                                            let prevStr = String(format: "%.1f", locale: Locale(identifier: "es_ES"), prev)
                                            return "\(prevStr) → \(nextStr) ms"
                                        }
                                        return "\(nextStr) ms"
                                    }()
                                    HStack(alignment: .top, spacing: 6) {
                                        Text(hhmm)
                                            .font(ImprovingFont.microLabel(9.5))
                                            .monospacedDigit()
                                            .foregroundColor(BevelColors.textMuted)
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text("\(valStr) · \(ev.sourceLabel)")
                                                .font(ImprovingFont.caption(10.5))
                                                .fontWeight(.semibold)
                                                .foregroundColor(BevelColors.textPrimary)
                                            Text(ev.reason)
                                                .font(ImprovingFont.caption(9.5))
                                                .foregroundColor(BevelColors.textSecondary)
                                        }
                                    }
                                }
                            }
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 8).fill(BevelColors.card.opacity(0.6)))
                        }

                        if prov.hasDivergenceWarning, let div = prov.divergenceSummary {
                            HStack(alignment: .top, spacing: 6) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .font(.system(size: 11))
                                    .foregroundColor(BevelColors.amberStart)
                                Text(div)
                                    .font(ImprovingFont.caption(10.5))
                                    .foregroundColor(BevelColors.amberStart)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .padding(8)
                            .background(RoundedRectangle(cornerRadius: 8).fill(BevelColors.amberSoftBg))
                        }

                        Button {
                            AppHaptics.selection()
                            store.reconcileAllHistoryFromRawLayers(bypassMorningLock: true)
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "arrow.triangle.2.circlepath")
                                    .font(.system(size: 11, weight: .bold))
                                Text("Reconciliar capas ahora")
                                    .font(ImprovingFont.caption(11.5))
                                    .fontWeight(.semibold)
                            }
                            .foregroundColor(BevelColors.skyBlue)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(RoundedRectangle(cornerRadius: 9).fill(BevelColors.skySoftBg))
                        }
                        .buttonStyle(.plain)
                        .padding(.top, 2)
                    }
                    .padding(.top, 6)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "checklist.checked")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(BevelColors.skyBlue)
                        Text("Auditoría de fusión de hoy (WHOOP vs Watch)")
                            .font(ImprovingFont.caption(11.5))
                            .fontWeight(.semibold)
                            .foregroundColor(BevelColors.textPrimary)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(BevelColors.cardSubtle))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(BevelColors.cardBorder, lineWidth: 0.6))
            }
        }
    }

    private func wearStatusPill(icon: String, label: String, status: DeviceWearStatus) -> some View {
        let fg: Color = {
            switch status {
            case .worn: return BevelColors.emeraldEnd
            case .offWrist: return BevelColors.amberStart
            case .unknown: return BevelColors.textMuted
            }
        }()
        let bg: Color = {
            switch status {
            case .worn: return BevelColors.greenSoftBg
            case .offWrist: return BevelColors.amberSoftBg
            case .unknown: return BevelColors.card
            }
        }()
        return HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 10.5, weight: .semibold))
            Text(label)
                .font(ImprovingFont.microLabel(9.5))
                .lineLimit(1)
                .minimumScaleFactor(0.82)
        }
        .foregroundColor(fg)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(Capsule().fill(bg))
    }

    private func fusionAuditRow(_ label: String, source: String, detail: String?) -> some View {
        VStack(alignment: .leading, spacing: 1.5) {
            HStack {
                Text(label)
                    .font(ImprovingFont.caption(11))
                    .foregroundColor(BevelColors.textMuted)
                Spacer()
                Text(source)
                    .font(ImprovingFont.caption(11))
                    .fontWeight(.semibold)
                    .foregroundColor(BevelColors.textPrimary)
            }
            if let detail, !detail.isEmpty {
                Text(detail)
                    .font(ImprovingFont.caption(10))
                    .monospacedDigit()
                    .foregroundColor(BevelColors.textSecondary)
            }
        }
    }

    private func fusionSleepDetail(_ p: DayFusionProvenance) -> String? {
        var parts: [String] = []
        if let w = p.watchSleepMinutes { parts.append("Watch \(w / 60)h \(String(format: "%02d", w % 60))m") }
        if let wh = p.whoopSleepMinutes { parts.append("WHOOP \(wh / 60)h \(String(format: "%02d", wh % 60))m") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func fusionHrvDetail(_ p: DayFusionProvenance) -> String? {
        var parts: [String] = []
        if let wh = p.whoopHrvMs { parts.append(String(format: "WHOOP %.1f ms", locale: Locale(identifier: "es_ES"), wh)) }
        if let w = p.watchHrvMs { parts.append(String(format: "Watch %.1f ms", locale: Locale(identifier: "es_ES"), w)) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func fusionRhrDetail(_ p: DayFusionProvenance) -> String? {
        var parts: [String] = []
        if let wh = p.whoopRhrBpm { parts.append(String(format: "WHOOP %.1f ppm", locale: Locale(identifier: "es_ES"), wh)) }
        if let w = p.watchRhrBpm { parts.append(String(format: "Watch %.1f ppm", locale: Locale(identifier: "es_ES"), w)) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var hardwareTogglesSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle(isOn: Binding(
                get: { store.whoopFirmwareAlarmSyncEnabled },
                set: { store.setWhoopFirmwareAlarmSync($0) }
            )) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Alarma háptica en pulsera WHOOP")
                        .font(ImprovingFont.caption(12))
                        .fontWeight(.semibold)
                        .foregroundColor(BevelColors.textPrimary)
                    Text("Replica tu hora de despertar en el firmware de tu \(store.preferredWhoopModel.displayName) si duermes sin Apple Watch.")
                        .font(ImprovingFont.caption(10.5))
                        .foregroundColor(BevelColors.textMuted)
                }
            }
            .tint(BevelColors.emeraldEnd)

            WhoopAlarmReadbackRow(store: store, telemetry: store.liveBleTelemetry)
            WhoopBleClockDriftBanner(telemetry: store.liveBleTelemetry)
            WhoopBleHealthDiagnosticsBanner(store: store, telemetry: store.liveBleTelemetry)

            Toggle(isOn: Binding(
                get: { store.whoopBroadcastHrEnabled },
                set: { store.setWhoopBroadcastHr($0) }
            )) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Emitir FC estándar por Bluetooth (0x180D)")
                        .font(ImprovingFont.caption(12))
                        .fontWeight(.semibold)
                        .foregroundColor(BevelColors.textPrimary)
                    Text("Permite usar tu \(store.preferredWhoopModel.displayName) como sensor de pulso en cintas, ciclocomputadores o relojes.")
                        .font(ImprovingFont.caption(10.5))
                        .foregroundColor(BevelColors.textMuted)
                }
            }
            .tint(BevelColors.skyBlue)

            PhoneBleHrBroadcasterRow(store: store, telemetry: store.liveBleTelemetry)

            Toggle(isOn: Binding(
                get: { store.whoopWorkoutHapticsEnabled },
                set: { store.setWhoopWorkoutHaptics($0) }
            )) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Hápticos en descansos y fuerza VBT")
                        .font(ImprovingFont.caption(12))
                        .fontWeight(.semibold)
                        .foregroundColor(BevelColors.textPrimary)
                    Text("Vibra en tu WHOOP al terminar el descanso, cerrar una serie o superar 20 % de pérdida de velocidad.")
                        .font(ImprovingFont.caption(10.5))
                        .foregroundColor(BevelColors.textMuted)
                }
            }
            .tint(BevelColors.periwinkleStart)

            Toggle(isOn: Binding(
                get: { store.notificationSettings.autoWhoopWorkoutDetectionEnabled },
                set: { val in
                    var cfg = store.notificationSettings
                    cfg.autoWhoopWorkoutDetectionEnabled = val
                    store.updateNotificationSettings(cfg, promptPermission: false)
                    store.reconcileAllHistoryFromRawLayers(triggerNapNotifications: false)
                }
            )) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Detectar entrenos automáticamente (solo WHOOP)")
                        .font(ImprovingFont.caption(12))
                        .fontWeight(.semibold)
                        .foregroundColor(BevelColors.textPrimary)
                    Text("Actívalo solo si entrenas sin Apple Watch. Desactivado evita falsos entrenos; tus zonas de FC y esfuerzo diario se siguen calculando.")
                        .font(ImprovingFont.caption(10.5))
                        .foregroundColor(BevelColors.textMuted)
                }
            }
            .tint(BevelColors.emeraldEnd)

            // Advanced WHOOP 4.0 hardware tools: Live 437 Hz Optical PPG, 7 haptic patterns, Body Location (cmd 84), Rename (cmd 77)
            WhoopHardwareToolsPanel(
                store: store,
                telemetry: store.liveBleTelemetry,
                showHapticPatternsExpanded: $showHapticPatternsExpanded,
                onOpenOpticalPpg: {
                    AppHaptics.lightImpact()
                    showOpticalPpgSheet = true
                },
                onOpenVagalResonance: {
                    AppHaptics.lightImpact()
                    showVagalResonanceSheet = true
                },
                onOpenCardioCoach: {
                    AppHaptics.lightImpact()
                    showCardioCoachSheet = true
                },
                onOpenOrthostatic: {
                    AppHaptics.lightImpact()
                    showOrthostaticSheet = true
                },
                onOpenRename: {
                    renameDraft = store.whoopDeviceName
                    AppHaptics.lightImpact()
                    showRenameSheet = true
                }
            )

            if store.whoopHasSavedStrap {
                HStack {
                    Label("Reconexión automática BLE activa", systemImage: "arrow.triangle.2.circlepath.circle.fill")
                        .font(ImprovingFont.caption(10.5))
                        .foregroundColor(BevelColors.emeraldEnd)
                    Spacer()
                    Button("Olvidar pulsera", role: .destructive) {
                        store.forgetPairedWhoopStrap()
                    }
                    .font(ImprovingFont.caption(10.5))
                }
                .padding(.top, 2)
            }

            // Phase 6: 48-hour anonymized dual-sensor diagnostic JSON export + live confidence & LTHR badge
            HStack(spacing: 8) {
                Label("\(store.todayConfidenceEvaluation.tier.displayLabel) · LTHR \(store.dynamicLthrEstimate.lthrBpm) ppm", systemImage: "waveform.path.ecg")
                    .font(ImprovingFont.caption(10.5))
                    .foregroundColor(BevelColors.textSecondary)
                    .lineLimit(1)
                Spacer()
                Button {
                    let diagJson = store.exportDualSensorDiagnosticsJson()
                    UIPasteboard.general.setItems(
                        [[UTType.plainText.identifier: diagJson]],
                        options: [
                            .localOnly: true,
                            .expirationDate: Date().addingTimeInterval(120)
                        ]
                    )
                    AppHaptics.lightImpact()
                    diagnosticCopied = true
                } label: {
                    Label(diagnosticCopied ? "Copiado 48h" : "Diagnóstico 48h", systemImage: diagnosticCopied ? "checkmark.circle.fill" : "doc.on.doc")
                        .font(ImprovingFont.caption(10.5))
                        .fontWeight(.semibold)
                        .foregroundColor(diagnosticCopied ? BevelColors.emeraldEnd : BevelColors.skyBlue)
                }
            }
            .padding(.top, 2)
        }
    }

    private var pairingTipBox: some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: "info.circle.fill")
                .font(.system(size: 12))
                .foregroundColor(BevelColors.amberStart)
                .padding(.top, 1)
            Text("Emparejamiento directo WHOOP 4.0 / 5.0: desvincula primero la app oficial de WHOOP en Ajustes → Bluetooth, quítate la pulsera, dale doble toque y mantén pulsado hasta que el LED parpadee azul, y pulsa «Escanear».")
                .font(ImprovingFont.caption(10.5))
                .foregroundColor(BevelColors.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(9)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(BevelColors.amberStart.opacity(0.09)))
    }
}

/// Isolated header observing `LiveBleTelemetryState` so backlog page ticks & reconnecting transitions
/// ONLY redraw this compact header instead of the full Settings screen!
private struct WhoopBleStatusHeaderRow: View {
    var store: ImprovingStore
    var telemetry: LiveBleTelemetryState

    private var isReconnecting: Bool {
        !store.whoopConnected && (telemetry.connectionState == .connecting || telemetry.connectionState == .discovering)
    }

    private var statusSubtitle: String {
        if store.whoopOffloadingHistory {
            let chunks = telemetry.offloadChunksAcked
            let pctStr = telemetry.offloadProgress.map { "\(Int(($0 * 100).rounded()))%" }
            if let startPages = telemetry.offloadSessionStartBacklogPages, startPages > 0,
               let remRaw = telemetry.backlogPagesBehind {
                let rem = min(startPages, max(0, remRaw))
                let done = max(0, startPages - rem)
                let doneStr = WhoopOffloadProgressCard.formatPagesCount(done)
                let startStr = WhoopOffloadProgressCard.formatPagesCount(startPages)
                let remStr = WhoopOffloadProgressCard.formatPagesCount(rem)
                if let pct = pctStr {
                    return "Descargando \(pct) · \(doneStr)/\(startStr) págs. (quedan \(remStr))"
                }
                return "Descargando \(doneStr)/\(startStr) págs. (quedan \(remStr))"
            }
            if let pages = telemetry.backlogPagesBehind, pages > 0 {
                let pStr = WhoopOffloadProgressCard.formatPagesCount(pages)
                if let pct = pctStr {
                    return "Descargando \(pct) · \(chunks) bloques (quedan \(pStr) págs.)"
                }
                return chunks > 0
                    ? "Descargando historial… (\(pStr) págs. · \(chunks) bloques)"
                    : "Descargando historial… (\(pStr) págs. pendientes)"
            }
            if let pct = pctStr {
                return "Descargando \(pct) · \(chunks) bloques guardados"
            }
            return chunks > 0
                ? "Descargando historial… · \(chunks) bloques"
                : "Descargando historial de la pulsera…"
        }
        if store.whoopConnected {
            var parts: [String] = []
            if telemetry.isCharging {
                parts.append("⚡ Cargando")
            } else if let syncedUnix = telemetry.lastSyncedChunkUnix, syncedUnix > 1_700_000_000 {
                let dt = Date(timeIntervalSince1970: TimeInterval(syncedUnix))
                let hhmm = AppFormatters.hhmmString(from: dt)
                if Calendar.current.isDateInToday(dt) {
                    parts.append("Al día · \(hhmm)")
                } else {
                    parts.append("Al día · \(AppFormatters.dMMM.string(from: dt)) \(hhmm)")
                }
            } else {
                parts.append("Conectado · 2º plano activo")
            }
            if let batt = store.whoopBatteryPct { parts.append("Batería \(batt)%") }
            if let pack = telemetry.batteryPackPercent, telemetry.isCharging { parts.append("Pack \(pack)%") }
            if let fw = store.whoopFirmwareVersion, !fw.isEmpty { parts.append("FW \(fw)") }
            return parts.joined(separator: " · ")
        }
        if telemetry.rapidReconnectPaused {
            return "Enlace BLE en pausa · Toca Reintentar conexión"
        }
        if isReconnecting {
            return "Reconectando automáticamente con tu WHOOP…"
        }
        if store.whoopScanning {
            return "Buscando \(store.preferredWhoopModel.displayName)…"
        }
        let cachedDays = telemetry.cachedDaysCount
        if store.whoopHasSavedStrap {
            return cachedDays > 0
                ? "Emparejada en espera · \(cachedDays)d guardados"
                : "Emparejada · Pulsa Reconectar si pausaste el enlace"
        }
        return cachedDays > 0
            ? "Desconectado · \(cachedDays)d guardados para fusión"
            : "Conexión BLE directa · Sin suscripción WHOOP"
    }

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle()
                    .fill(store.whoopConnected ? BevelColors.greenSoftBg : (isReconnecting ? BevelColors.skySoftBg : BevelColors.cardSubtle))
                    .frame(width: 40, height: 40)
                if isReconnecting {
                    ProgressView()
                        .scaleEffect(0.8)
                        .tint(BevelColors.skyBlue)
                } else {
                    Image(systemName: "wave.3.right.circle.fill")
                        .font(.system(size: 22))
                        .foregroundColor(store.whoopConnected ? BevelColors.emeraldEnd : BevelColors.periwinkleStart)
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("\(store.whoopConnected || store.whoopHasSavedStrap ? store.whoopDeviceName : store.preferredWhoopModel.displayName) + Apple Watch")
                    .font(ImprovingFont.cardTitle(15))
                    .foregroundColor(BevelColors.textPrimary)
                    .lineLimit(1)
                Text(statusSubtitle)
                    .font(ImprovingFont.caption(11.5))
                    .foregroundColor(store.whoopConnected ? BevelColors.emeraldEnd : (isReconnecting ? BevelColors.skyBlue : BevelColors.textSecondary))
                    .lineLimit(2)
            }
            Spacer(minLength: 6)

            if store.whoopOffloadingHistory {
                Button("Parar") {
                    store.abortWhoopSync()
                }
                .font(ImprovingFont.caption(12))
                .fontWeight(.bold)
                .foregroundColor(.white)
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .background(Capsule().fill(BevelColors.coralHigh))
            } else {
                let btnLabel = store.whoopScanning ? "Detener" : (store.whoopConnected ? "Sync" : (store.whoopHasSavedStrap ? "Reconectar" : "Escanear"))
                Button(btnLabel) {
                    AppHaptics.selection()
                    if store.whoopConnected { store.forceWhoopSync() } else { store.toggleWhoopScan() }
                }
                .font(ImprovingFont.caption(12))
                .fontWeight(.bold)
                .foregroundColor(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Capsule().fill(store.whoopConnected ? BevelColors.emeraldEnd : BevelColors.indigoEnd))
            }
        }
    }
}

/// Real-time determinate download progress card for WHOOP historical flash offload.
/// Observes `LiveBleTelemetryState` in isolation so 5–10 Hz chunk/packet updates never redraw parent screens.
struct WhoopOffloadProgressCard: View {
    var telemetry: LiveBleTelemetryState
    var compact: Bool = false
    var onTap: (() -> Void)? = nil

    private static let timeFmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "es_ES")
        f.dateFormat = "HH:mm"
        return f
    }()

    private static let dayTimeFmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "es_ES")
        f.dateFormat = "d MMM HH:mm"
        return f
    }()

    private static let pagesFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.locale = Locale(identifier: "es_ES")
        return f
    }()

    static func formatPagesCount(_ count: Int) -> String {
        let clamped = max(0, count)
        return pagesFormatter.string(from: NSNumber(value: clamped)) ?? "\(clamped)"
    }

    private var formattedCursorLabel: String? {
        guard let unix = telemetry.offloadCurrentChunkUnix else { return nil }
        let dt = Date(timeIntervalSince1970: TimeInterval(unix))
        if Calendar.current.isDateInToday(dt) {
            return "Por: hoy \(Self.timeFmt.string(from: dt))"
        }
        return "Por: \(Self.dayTimeFmt.string(from: dt))"
    }

    static func formatThroughputAndEta(pagesPerSecond: Double?, etaSeconds: Int?) -> String? {
        guard let rate = pagesPerSecond, rate >= 0.1 else { return nil }
        let rateStr: String = rate >= 10.0
            ? "\(Int(rate.rounded())) págs/s"
            : String(format: "%.1f págs/s", locale: Locale(identifier: "es_ES"), rate)
        guard let eta = etaSeconds, eta > 0 else { return rateStr }
        let etaStr: String
        if eta < 60 {
            etaStr = "~\(eta) s"
        } else if eta < 3600 {
            let mins = max(1, Int((Double(eta) / 60.0).rounded()))
            etaStr = "~\(mins) min"
        } else {
            let hrs = eta / 3600
            let mins = (eta % 3600) / 60
            etaStr = mins > 0 ? "~\(hrs) h \(mins) min" : "~\(hrs) h"
        }
        return "\(rateStr) · \(etaStr)"
    }

    var body: some View {
        if telemetry.isOffloadingHistory {
            let pct = max(0.0, min(1.0, telemetry.offloadProgress ?? 0.0))
            let pctInt = Int((pct * 100.0).rounded())
            let speedEtaLabel = Self.formatThroughputAndEta(
                pagesPerSecond: telemetry.offloadPagesPerSecond,
                etaSeconds: telemetry.offloadEstimatedSecondsRemaining
            )

            let content = VStack(alignment: .leading, spacing: compact ? 6 : 8) {
                HStack(spacing: 6) {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.system(size: compact ? 12 : 14, weight: .bold))
                        .foregroundColor(BevelColors.emeraldEnd)
                    Text(compact ? "Sincronizando WHOOP" : "Descargando historial WHOOP")
                        .font(ImprovingFont.caption(compact ? 11.5 : 12.5))
                        .fontWeight(.semibold)
                        .foregroundColor(BevelColors.textPrimary)
                        .lineLimit(1)
                    if telemetry.offloadBatchIndex > 1 {
                        Text("Tanda \(telemetry.offloadBatchIndex)")
                            .font(ImprovingFont.microLabel(9.5))
                            .foregroundColor(BevelColors.skyBlue)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(BevelColors.skySoftBg))
                    }
                    Spacer(minLength: 4)
                    Text("\(pctInt)%")
                        .font(ImprovingFont.caption(compact ? 12 : 13))
                        .fontWeight(.bold)
                        .monospacedDigit()
                        .foregroundColor(BevelColors.emeraldEnd)
                }

                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(BevelColors.trackGroove)
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [BevelColors.emeraldEnd, BevelColors.skyBlue],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: pct > 0 ? max(8, geo.size.width * pct) : 6)
                            .animation(.easeOut(duration: 0.25), value: pct)
                    }
                }
                .frame(height: compact ? 6 : 8)

                HStack(spacing: 6) {
                    let progressDetailText: String = {
                        if let startPages = telemetry.offloadSessionStartBacklogPages, startPages > 0,
                           let remRaw = telemetry.backlogPagesBehind {
                            let rem = min(startPages, max(0, remRaw))
                            let done = max(0, startPages - rem)
                            return "\(Self.formatPagesCount(done)) / \(Self.formatPagesCount(startPages)) págs. · quedan \(Self.formatPagesCount(rem))"
                        }
                        if let remRaw = telemetry.backlogPagesBehind, remRaw > 0 {
                            return "\(telemetry.offloadChunksAcked) bloques · quedan \(Self.formatPagesCount(remRaw)) págs."
                        }
                        return "\(telemetry.offloadChunksAcked) bloques · \(telemetry.offloadFramesThisSession) paq."
                    }()
                    Text(progressDetailText)
                        .font(ImprovingFont.caption(10.5))
                        .monospacedDigit()
                        .foregroundColor(BevelColors.textSecondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                    Spacer(minLength: 4)
                    if let speedEtaLabel {
                        Text(speedEtaLabel)
                            .font(ImprovingFont.caption(10.5))
                            .fontWeight(.semibold)
                            .monospacedDigit()
                            .foregroundColor(BevelColors.emeraldEnd)
                            .lineLimit(1)
                    } else if let cursor = formattedCursorLabel {
                        Text(cursor)
                            .font(ImprovingFont.caption(10.5))
                            .monospacedDigit()
                            .foregroundColor(BevelColors.skyBlue)
                            .lineLimit(1)
                    }
                }

                if !compact, speedEtaLabel != nil, let cursor = formattedCursorLabel {
                    HStack(spacing: 6) {
                        Text(cursor)
                            .font(ImprovingFont.caption(10))
                            .monospacedDigit()
                            .foregroundColor(BevelColors.skyBlue)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        if let rem = telemetry.backlogPagesBehind, rem > 2_000 {
                            Text("Mantén la app abierta para velocidad BLE máxima")
                                .font(ImprovingFont.caption(9.5))
                                .foregroundColor(BevelColors.textMuted)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                    }
                }
            }
            .padding(.horizontal, compact ? 12 : 11)
            .padding(.vertical, compact ? 9 : 10)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(compact ? BevelColors.greenSoftBg : BevelColors.cardSubtle)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(BevelColors.emeraldEnd.opacity(compact ? 0.30 : 0.22), lineWidth: 0.8)
            )

            if let onTap {
                Button(action: onTap) { content }
                    .buttonStyle(.plain)
            } else {
                content
            }
        }
    }
}

private struct WhoopBleClockDriftBanner: View {
    var telemetry: LiveBleTelemetryState

    var body: some View {
        if let drift = telemetry.clockDriftSeconds, abs(drift) > 60 {
            HStack(alignment: .top, spacing: 6) {
                Image(systemName: "clock.badge.exclamationmark")
                    .font(.system(size: 11.5))
                    .foregroundColor(BevelColors.amberStart)
                    .padding(.top, 1)
                Text("Desfase detectado en el reloj interno de la WHOOP (\(drift) s). Mantén activa tu alarma de respaldo en iPhone/Watch.")
                    .font(ImprovingFont.caption(10.5))
                    .foregroundColor(BevelColors.amberStart)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(BevelColors.amberStart.opacity(0.10)))
        }
    }
}

private struct WhoopAlarmReadbackRow: View {
    var store: ImprovingStore
    var telemetry: LiveBleTelemetryState

    private var canRunCommand: Bool {
        store.whoopConnected && !telemetry.isOffloadingHistory && !telemetry.helloSuppressedForStrap
    }

    var body: some View {
        if store.whoopFirmwareAlarmSyncEnabled && (store.whoopConnected || telemetry.alarmReadbackStatusText != nil) {
            VStack(alignment: .leading, spacing: 6) {
                if let status = telemetry.alarmReadbackStatusText {
                    HStack(spacing: 6) {
                        Image(systemName: telemetry.verifiedAlarmEpochSec != nil ? "checkmark.seal.fill" : "bell.badge")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(telemetry.verifiedAlarmEpochSec != nil ? BevelColors.emeraldEnd : BevelColors.skyBlue)
                        Text(status)
                            .font(ImprovingFont.caption(10.5))
                            .fontWeight(.semibold)
                            .foregroundColor(telemetry.verifiedAlarmEpochSec != nil ? BevelColors.emeraldEnd : BevelColors.textSecondary)
                        Spacer()
                    }
                }
                if store.whoopConnected {
                    HStack(spacing: 8) {
                        Button {
                            AppHaptics.lightImpact()
                            store.verifyWhoopStrapAlarm()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "checkmark.circle")
                                    .font(.system(size: 10.5, weight: .semibold))
                                Text("Verificar (cmd 67)")
                                    .font(ImprovingFont.caption(10.5))
                                    .fontWeight(.semibold)
                            }
                            .foregroundColor(BevelColors.skyBlue)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(BevelColors.skySoftBg))
                        }
                        .buttonStyle(.plain)
                        .disabled(!canRunCommand)
                        .opacity(canRunCommand ? 1.0 : 0.45)

                        Button {
                            AppHaptics.lightImpact()
                            store.testWhoopStrapAlarmNow()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "alarm.waves.left.and.right")
                                    .font(.system(size: 10.5, weight: .semibold))
                                Text("Probar alarma (cmd 68)")
                                    .font(ImprovingFont.caption(10.5))
                                    .fontWeight(.semibold)
                            }
                            .foregroundColor(BevelColors.periwinkleStart)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(BevelColors.periwinkleStart.opacity(0.12)))
                        }
                        .buttonStyle(.plain)
                        .disabled(!canRunCommand)
                        .opacity(canRunCommand ? 1.0 : 0.45)
                    }
                }
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(BevelColors.cardSubtle))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(BevelColors.cardBorder, lineWidth: 0.6))
        }
    }
}

private struct WhoopBleHealthDiagnosticsBanner: View {
    var store: ImprovingStore
    var telemetry: LiveBleTelemetryState
    @State private var showRebootConfirm = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if store.whoopConnected {
                HStack(spacing: 6) {
                    Image(systemName: telemetry.encryptedBondVerified ? "lock.shield.fill" : "dot.radiowaves.left.and.right")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundColor(telemetry.encryptedBondVerified ? BevelColors.emeraldEnd : BevelColors.amberStart)
                    Text(telemetry.encryptedBondVerified ? "Enlace cifrado verificado" : (telemetry.helloSuppressedForStrap ? "Modo FC en directo (sin bond cifrado)" : "Verificando enlace cifrado…"))
                        .font(ImprovingFont.caption(10.5))
                        .fontWeight(.semibold)
                        .foregroundColor(telemetry.encryptedBondVerified ? BevelColors.emeraldEnd : BevelColors.textSecondary)
                    Spacer()
                    if let syncTxt = telemetry.lastSyncAttributionText {
                        Text(syncTxt)
                            .font(ImprovingFont.caption(10))
                            .foregroundColor(BevelColors.textMuted)
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(BevelColors.cardSubtle))
            }

            if telemetry.helloSuppressedForStrap {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "info.circle.fill")
                        .font(.system(size: 11))
                        .foregroundColor(BevelColors.skyBlue)
                        .padding(.top, 1)
                    Text("WHOOP 5/MG en modo FC estable: CLIENT_HELLO pausado para evitar desconexiones continuas. Pon la pulsera en modo emparejamiento y pulsa Conectar para reintentar.")
                        .font(ImprovingFont.caption(10))
                        .foregroundColor(BevelColors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(BevelColors.skySoftBg))
            }

            if telemetry.stuckStrapDetected {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 11.5))
                            .foregroundColor(BevelColors.amberStart)
                            .padding(.top, 1)
                        Text("Tu WHOOP indica registros nuevos pero lleva varios intentos sin enviar datos. Un reinicio remoto suele desbloquear el reloj interno.")
                            .font(ImprovingFont.caption(10.5))
                            .foregroundColor(BevelColors.amberStart)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if store.whoopConnected && telemetry.encryptedBondVerified {
                        Button {
                            AppHaptics.warning()
                            showRebootConfirm = true
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "arrow.clockwise.circle.fill")
                                    .font(.system(size: 11))
                                Text("Reiniciar pulsera WHOOP (cmd 29)")
                                    .font(ImprovingFont.caption(11))
                                    .fontWeight(.semibold)
                            }
                            .foregroundColor(BevelColors.coralHigh)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 8).fill(BevelColors.coralHigh.opacity(0.12)))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(9)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(BevelColors.amberStart.opacity(0.10)))
                .confirmationDialog(
                    "¿Reiniciar tu pulsera WHOOP?",
                    isPresented: $showRebootConfirm,
                    titleVisibility: .visible
                ) {
                    Button("Reiniciar pulsera (cmd 29)", role: .destructive) {
                        store.rebootConnectedWhoopStrap()
                    }
                    Button("Cancelar", role: .cancel) {}
                } message: {
                    Text("No se borrarán tus datos guardados. La pulsera se desconectará unos 15 segundos y volverá a enlazar automáticamente (Apple Watch seguirá cubriendo tu FC mientras tanto).")
                }
            }
        }
    }
}

private struct PhoneBleHrBroadcasterRow: View {
    var store: ImprovingStore
    var telemetry: LiveBleTelemetryState

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle(isOn: Binding(
                get: { store.phoneBleHrBroadcasterEnabled },
                set: { store.setPhoneBleHrBroadcaster($0) }
            )) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Re-emitir FC desde este iPhone (BLE 0x180D)")
                        .font(ImprovingFont.caption(12))
                        .fontWeight(.semibold)
                        .foregroundColor(BevelColors.textPrimary)
                    Text("Convierte tu iPhone en sensor de pulso «Improving HR» para cintas, Zwift, Peloton o ciclocomputadores (funciona con WHOOP 4.0, 5.0/MG y Helio).")
                        .font(ImprovingFont.caption(10.5))
                        .foregroundColor(BevelColors.textMuted)
                }
            }
            .tint(BevelColors.skyBlue)

            if store.phoneBleHrBroadcasterEnabled {
                HStack(spacing: 6) {
                    Circle()
                        .fill(telemetry.phoneHrBroadcasterAdvertising ? BevelColors.emeraldEnd : BevelColors.amberStart)
                        .frame(width: 7, height: 7)
                    if let note = telemetry.phoneHrBroadcasterStatusNote {
                        Text(note)
                            .font(ImprovingFont.caption(10.5))
                            .foregroundColor(BevelColors.amberStart)
                    } else if telemetry.phoneHrBroadcasterAdvertising {
                        Text(
                            telemetry.phoneHrBroadcasterSubscribers > 0
                                ? "Emitiendo «Improving HR» · \(telemetry.phoneHrBroadcasterSubscribers) receptor\(telemetry.phoneHrBroadcasterSubscribers == 1 ? "" : "es") conectado\(telemetry.phoneHrBroadcasterSubscribers == 1 ? "" : "s")"
                                : "Emitiendo «Improving HR» · esperando cinta/app BLE…"
                        )
                        .font(ImprovingFont.caption(10.5))
                        .fontWeight(.semibold)
                        .foregroundColor(BevelColors.emeraldEnd)
                    } else {
                        Text("Activando periférico BLE en el iPhone…")
                            .font(ImprovingFont.caption(10.5))
                            .foregroundColor(BevelColors.textSecondary)
                    }
                    Spacer()
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(BevelColors.cardSubtle))
            }
        }
    }
}

private struct WhoopBleLogsIsolatedBox: View {
    var telemetry: LiveBleTelemetryState

    var body: some View {
        if !telemetry.bleLogs.isEmpty {
            VStack(alignment: .leading, spacing: 3) {
                ForEach(Array(telemetry.bleLogs.prefix(3).enumerated()), id: \.offset) { _, line in
                    Text("• \(line)")
                        .font(ImprovingFont.caption(10.5))
                        .foregroundColor(BevelColors.textMuted)
                        .lineLimit(2)
                }
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10).fill(BevelColors.cardSubtle))
        }
    }
}

private struct WhoopBleConnectedRowView: View {
    var telemetry: LiveBleTelemetryState
    let onBuzz: () -> Void
    let onDisconnect: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            if telemetry.isCharging {
                HStack(spacing: 3) {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 9.5, weight: .bold))
                    Text(telemetry.batteryPackPercent.map { "Cargando (Pack \($0)%)" } ?? "Cargando")
                        .font(ImprovingFont.caption(10.5))
                        .fontWeight(.bold)
                        .monospacedDigit()
                }
                .foregroundColor(BevelColors.emeraldEnd)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(Capsule().fill(BevelColors.emeraldEnd.opacity(0.15)))
            }
            if let liveHr = telemetry.liveHrBpm {
                Text("FC: \(liveHr) ppm")
                    .font(ImprovingFont.caption(11.5))
                    .fontWeight(.semibold)
                    .monospacedDigit()
                    .foregroundColor(BevelColors.emeraldEnd)
            }
            Text("Pkts: \(telemetry.packetsReceived)")
                .font(ImprovingFont.caption(11))
                .monospacedDigit()
                .foregroundColor(BevelColors.textMuted)
            if telemetry.cachedDaysCount > 0 {
                Text("· \(telemetry.cachedDaysCount)d")
                    .font(ImprovingFont.caption(11))
                    .monospacedDigit()
                    .foregroundColor(BevelColors.textMuted)
            }
            Spacer()
            Button("Vibrar", action: onBuzz)
                .font(ImprovingFont.caption(11.5))
                .fontWeight(.semibold)
                .foregroundColor(BevelColors.skyBlue)
            Button("Desconectar", role: .destructive, action: onDisconnect)
                .font(ImprovingFont.caption(11.5))
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 10).fill(BevelColors.cardSubtle))
    }
}

/// Isolated `@Observable` live WHOOP status chip inside the Settings summary header (zero Settings index redraws at 1 Hz!).
struct WhoopSettingsSummaryChip: View {
    var telemetry: LiveBleTelemetryState
    let isConnected: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 4) {
                if isConnected && telemetry.isCharging {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundColor(BevelColors.emeraldEnd)
                } else {
                    Circle()
                        .fill(isConnected ? BevelColors.emeraldEnd : BevelColors.textMuted.opacity(0.45))
                        .frame(width: 6.5, height: 6.5)
                }
                Text(labelText)
                    .font(ImprovingFont.caption(11))
                    .fontWeight(.semibold)
                    .monospacedDigit()
                    .foregroundColor(isConnected && telemetry.isCharging ? BevelColors.emeraldEnd : BevelColors.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 9).fill(
                    isConnected && telemetry.isCharging
                        ? BevelColors.emeraldEnd.opacity(0.14)
                        : BevelColors.cardSubtle
                )
            )
        }
        .buttonStyle(.plain)
    }

    private var labelText: String {
        guard isConnected else { return "WHOOP" }
        if telemetry.isCharging {
            return telemetry.batteryPercent.map { "WHOOP \($0)%" } ?? "Cargando"
        }
        if let hr = telemetry.liveHrBpm {
            return "WHOOP ♥\(hr)"
        }
        if let pct = telemetry.batteryPercent {
            return "WHOOP \(pct)%"
        }
        return "WHOOP ✓"
    }
}

// MARK: - WHOOP 4.0 Hardware Tools (437 Hz PPG Monitor, 7 Haptic Patterns, Body Location & Rename)

private struct WhoopHardwareToolsPanel: View {
    var store: ImprovingStore
    var telemetry: LiveBleTelemetryState
    @Binding var showHapticPatternsExpanded: Bool
    let onOpenOpticalPpg: () -> Void
    let onOpenVagalResonance: () -> Void
    let onOpenCardioCoach: () -> Void
    let onOpenOrthostatic: () -> Void
    let onOpenRename: () -> Void
    @State private var showRawLocationReport = false
    @State private var showExtendedBatteryReport = false
    @State private var showRebootConfirm = false

    private var canRunBleCommand: Bool {
        store.whoopConnected && !telemetry.isOffloadingHistory
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 6) {
                Image(systemName: "waveform.path.ecg.rectangle.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(BevelColors.emeraldEnd)
                Text("HERRAMIENTAS AVANZADAS \(store.preferredWhoopModel.displayName.uppercased())")
                    .font(ImprovingFont.microLabel(10))
                    .foregroundColor(BevelColors.textMuted)
                Spacer()
                if telemetry.isLiveOpticalStreaming {
                    Text("PPG 437 Hz")
                        .font(ImprovingFont.microLabel(9))
                        .foregroundColor(BevelColors.emeraldEnd)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(BevelColors.greenSoftBg))
                }
            }

            // 1. Live Raw Optical PPG Waveform Monitor (437 Hz)
            Button(action: onOpenOpticalPpg) {
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(BevelColors.greenSoftBg)
                            .frame(width: 32, height: 32)
                        Image(systemName: "waveform.path.ecg")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(BevelColors.emeraldEnd)
                    }
                    VStack(alignment: .leading, spacing: 1.5) {
                        Text("Monitor óptico PPG en directo (437 Hz)")
                            .font(ImprovingFont.caption(12))
                            .fontWeight(.semibold)
                            .foregroundColor(BevelColors.textPrimary)
                        Text("Onda verde cruda, perfusión, calidad de contacto y modulación respiratoria.")
                            .font(ImprovingFont.caption(10.5))
                            .foregroundColor(BevelColors.textSecondary)
                            .lineLimit(2)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(BevelColors.textMuted)
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(BevelColors.cardSubtle))
                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(BevelColors.cardBorder, lineWidth: 0.6))
            }
            .buttonStyle(.plain)
            .disabled(!canRunBleCommand || store.preferredWhoopModel == .whoop5mg)
            .opacity((canRunBleCommand && store.preferredWhoopModel != .whoop5mg) ? 1.0 : 0.52)

            // 1b. Quick Launch Row: Resonancia Vagal 437 Hz, Coach Cardio Zonas, Test Ortostático SNC
            HStack(spacing: 6) {
                Button(action: onOpenVagalResonance) {
                    VStack(spacing: 3) {
                        Image(systemName: "wind")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(BevelColors.emeraldEnd)
                        Text("Resonancia")
                            .font(ImprovingFont.microLabel(9))
                            .foregroundColor(BevelColors.textPrimary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 10).fill(BevelColors.cardSubtle))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(BevelColors.cardBorder, lineWidth: 0.6))
                }
                .buttonStyle(.plain)

                Button(action: onOpenCardioCoach) {
                    VStack(spacing: 3) {
                        Image(systemName: "figure.run")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(BevelColors.skyBlue)
                        Text("Zonas FC")
                            .font(ImprovingFont.microLabel(9))
                            .foregroundColor(BevelColors.textPrimary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 10).fill(BevelColors.cardSubtle))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(BevelColors.cardBorder, lineWidth: 0.6))
                }
                .buttonStyle(.plain)

                Button(action: onOpenOrthostatic) {
                    VStack(spacing: 3) {
                        Image(systemName: "figure.stand")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(BevelColors.periwinkleStart)
                        Text("Ortostático")
                            .font(ImprovingFont.microLabel(9))
                            .foregroundColor(BevelColors.textPrimary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 10).fill(BevelColors.cardSubtle))
                    .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(BevelColors.cardBorder, lineWidth: 0.6))
                }
                .buttonStyle(.plain)
            }

            // 1c. Passive Optical Strap Fit Guard (`signal_quality@82`)
            if let fit = store.whoopStrapFitReport() {
                let fitAccent: Color = {
                    switch fit.severity {
                    case .optimal: return BevelColors.emeraldEnd
                    case .attention: return BevelColors.amberStart
                    case .poorFit: return BevelColors.coralHigh
                    }
                }()
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Image(systemName: fit.severity == .optimal ? "checkmark.shield.fill" : "exclamationmark.triangle.fill")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(fitAccent)
                        Text("Ajuste óptico: \(fit.severity.spanishLabel)")
                            .font(ImprovingFont.caption(11))
                            .fontWeight(.semibold)
                            .foregroundColor(fitAccent)
                        Spacer()
                        Text("calidad \(fit.meanSignalQuality)")
                            .font(ImprovingFont.microLabel(9.5))
                            .monospacedDigit()
                            .foregroundColor(BevelColors.textMuted)
                    }
                    Text(fit.advice)
                        .font(ImprovingFont.caption(10))
                        .foregroundColor(BevelColors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(9)
                .background(RoundedRectangle(cornerRadius: 10).fill(BevelColors.cardSubtle))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(fitAccent.opacity(0.32), lineWidth: 0.7))
            }

            // 1d. Placement Auto-Calibration (Wrist vs. Bicep via cmd 84) + DLMO Haptic Toggle
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Calibración de ubicación (sueño y VBT)")
                        .font(ImprovingFont.caption(11.5))
                        .fontWeight(.semibold)
                        .foregroundColor(BevelColors.textPrimary)
                    Spacer()
                    Text(store.effectiveWhoopPlacement.spanishLabel)
                        .font(ImprovingFont.microLabel(9.5))
                        .foregroundColor(BevelColors.skyBlue)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(BevelColors.skySoftBg))
                }
                Picker("Ubicación", selection: Binding(
                    get: { store.whoopWearPlacementMode },
                    set: { store.setWhoopWearPlacementMode($0) }
                )) {
                    ForEach(WhoopWearPlacementMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                Text(store.effectiveWhoopPlacement == .bicep
                    ? "Modo Bíceps activo: umbral de quietud 0,020 g y cinemática lineal VBT 1,00×."
                    : "Modo Muñeca activo: calibración estándar de quietud (0,025 g) y cinemática VBT 1,00×.")
                    .font(ImprovingFont.caption(10))
                    .foregroundColor(BevelColors.textMuted)
            }
            .padding(9)
            .background(RoundedRectangle(cornerRadius: 10).fill(BevelColors.cardSubtle))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(BevelColors.cardBorder, lineWidth: 0.6))

            Toggle(isOn: Binding(
                get: { store.whoopCircadianDlmoHapticEnabled },
                set: { store.setWhoopCircadianDlmoHaptic($0) }
            )) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Aviso háptico de corte de luz (DLMO)")
                        .font(ImprovingFont.caption(11.5))
                        .fontWeight(.semibold)
                        .foregroundColor(BevelColors.textPrimary)
                    Text("Pulso suave en tu WHOOP al entrar en tu ventana circadiana de atenuación de luz (DLMO).")
                        .font(ImprovingFont.caption(10))
                        .foregroundColor(BevelColors.textMuted)
                }
            }
            .tint(BevelColors.periwinkleStart)

            // 2. 7 Native WHOOP 4.0 Haptic Patterns Tester (cmd 79)
            DisclosureGroup(isExpanded: $showHapticPatternsExpanded) {
                VStack(alignment: .leading, spacing: 7) {
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                        ForEach(WhoopHapticPattern.allCases) { pattern in
                            Button {
                                AppHaptics.selection()
                                store.sendWhoopHapticPattern(pattern)
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 4) {
                                        Image(systemName: "iphone.radiowaves.left.and.right")
                                            .font(.system(size: 10, weight: .semibold))
                                            .foregroundColor(BevelColors.periwinkleStart)
                                        Text(pattern.spanishName)
                                            .font(ImprovingFont.caption(11))
                                            .fontWeight(.semibold)
                                            .foregroundColor(BevelColors.textPrimary)
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.85)
                                    }
                                    Text(pattern.subtitle)
                                        .font(ImprovingFont.caption(9.5))
                                        .foregroundColor(BevelColors.textMuted)
                                        .lineLimit(1)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 7)
                                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(BevelColors.card))
                                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(BevelColors.cardBorder, lineWidth: 0.6))
                            }
                            .buttonStyle(.plain)
                            .disabled(!canRunBleCommand)
                        }
                    }

                    HStack {
                        Text("Pulsa cualquier patrón para probar el motor háptico en tu muñeca.")
                            .font(ImprovingFont.caption(10))
                            .foregroundColor(BevelColors.textMuted)
                        Spacer()
                        Button {
                            store.stopWhoopHaptics()
                        } label: {
                            Text("Detener")
                                .font(ImprovingFont.caption(10.5))
                                .fontWeight(.semibold)
                                .foregroundColor(BevelColors.coralHigh)
                        }
                        .disabled(!canRunBleCommand)
                    }
                }
                .padding(.top, 6)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "bell.and.waves.left.and.right.fill")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(BevelColors.periwinkleStart)
                    Text("Probar 7 patrones hápticos WHOOP (cmd 79)")
                        .font(ImprovingFont.caption(11.5))
                        .fontWeight(.semibold)
                        .foregroundColor(BevelColors.textPrimary)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(BevelColors.cardSubtle))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(BevelColors.cardBorder, lineWidth: 0.6))

            // 3. Body Location Probe (cmd 84) & BLE Strap Rename (cmd 77)
            HStack(spacing: 8) {
                Button {
                    AppHaptics.lightImpact()
                    store.probeWhoopBodyLocation()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "figure.stand")
                            .font(.system(size: 11.5, weight: .semibold))
                        Text("Ubicación (cmd 84)")
                            .font(ImprovingFont.caption(11.5))
                            .fontWeight(.semibold)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                    .foregroundColor(BevelColors.skyBlue)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(BevelColors.skySoftBg))
                }
                .buttonStyle(.plain)
                .disabled(!canRunBleCommand || store.preferredWhoopModel == .whoop5mg)
                .opacity((canRunBleCommand && store.preferredWhoopModel != .whoop5mg) ? 1.0 : 0.5)

                Button(action: onOpenRename) {
                    HStack(spacing: 5) {
                        Image(systemName: "pencil.line")
                            .font(.system(size: 11.5, weight: .semibold))
                        Text("Renombrar BLE")
                            .font(ImprovingFont.caption(11.5))
                            .fontWeight(.semibold)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                    .foregroundColor(BevelColors.textPrimary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(BevelColors.cardSubtle))
                    .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(BevelColors.cardBorder, lineWidth: 0.7))
                }
                .buttonStyle(.plain)
                .disabled(!canRunBleCommand || store.preferredWhoopModel == .whoop5mg)
                .opacity((canRunBleCommand && store.preferredWhoopModel != .whoop5mg) ? 1.0 : 0.5)
            }

            if let loc = telemetry.latestBodyLocation {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundColor(BevelColors.emeraldEnd)
                        Text("Ubicación detectada: \(loc.spanishLabel)")
                            .font(ImprovingFont.caption(11))
                            .fontWeight(.semibold)
                            .foregroundColor(BevelColors.textPrimary)
                        if let conf = loc.confidenceRaw {
                            Text("· conf \(conf)")
                                .font(ImprovingFont.caption(10.5))
                                .monospacedDigit()
                                .foregroundColor(BevelColors.textSecondary)
                        }
                        Spacer()
                        Button(showRawLocationReport ? "Ocultar" : "Detalle") {
                            showRawLocationReport.toggle()
                        }
                        .font(ImprovingFont.caption(10))
                        .foregroundColor(BevelColors.skyBlue)
                    }
                    if showRawLocationReport {
                        Text(loc.rawReport)
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundColor(BevelColors.textSecondary)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(9)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(BevelColors.cardSubtle))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(BevelColors.cardBorder, lineWidth: 0.6))
            }

            // 4. Extended Battery / Pack Voltage Probe (cmd 98) & Remote Strap Reboot (cmd 29)
            HStack(spacing: 8) {
                Button {
                    AppHaptics.lightImpact()
                    store.probeWhoopExtendedBattery()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "battery.100.bolt")
                            .font(.system(size: 11.5, weight: .semibold))
                        Text("Batería / Pack (cmd 98)")
                            .font(ImprovingFont.caption(11.5))
                            .fontWeight(.semibold)
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                    }
                    .foregroundColor(BevelColors.emeraldEnd)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(BevelColors.greenSoftBg))
                }
                .buttonStyle(.plain)
                .disabled(!canRunBleCommand || telemetry.helloSuppressedForStrap)
                .opacity((canRunBleCommand && !telemetry.helloSuppressedForStrap) ? 1.0 : 0.5)

                Button {
                    AppHaptics.warning()
                    showRebootConfirm = true
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.clockwise.circle")
                            .font(.system(size: 11.5, weight: .semibold))
                        Text("Reiniciar (cmd 29)")
                            .font(ImprovingFont.caption(11.5))
                            .fontWeight(.semibold)
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                    }
                    .foregroundColor(BevelColors.coralHigh)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(BevelColors.coralHigh.opacity(0.11)))
                }
                .buttonStyle(.plain)
                .disabled(!canRunBleCommand || telemetry.helloSuppressedForStrap)
                .opacity((canRunBleCommand && !telemetry.helloSuppressedForStrap) ? 1.0 : 0.5)
            }
            .confirmationDialog(
                "¿Reiniciar tu pulsera WHOOP?",
                isPresented: $showRebootConfirm,
                titleVisibility: .visible
            ) {
                Button("Reiniciar pulsera (cmd 29)", role: .destructive) {
                    store.rebootConnectedWhoopStrap()
                }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("Útil si la pulsera se queda sin descargar datos o con el reloj desfasado. No borra datos; se reconectará en ~15 s.")
            }

            if let rep = telemetry.extendedBatteryReport {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Image(systemName: "bolt.batteryblock.fill")
                            .font(.system(size: 11))
                            .foregroundColor(BevelColors.emeraldEnd)
                        if let v = telemetry.extendedBatteryVoltageV {
                            Text(String(format: "Voltaje pack/celda: %.2f V", locale: Locale(identifier: "es_ES"), v))
                                .font(ImprovingFont.caption(11))
                                .fontWeight(.semibold)
                                .monospacedDigit()
                                .foregroundColor(BevelColors.textPrimary)
                        } else {
                            Text("Diagnóstico batería (cmd 98)")
                                .font(ImprovingFont.caption(11))
                                .fontWeight(.semibold)
                                .foregroundColor(BevelColors.textPrimary)
                        }
                        Spacer()
                        Button(showExtendedBatteryReport ? "Ocultar" : "Detalle") {
                            showExtendedBatteryReport.toggle()
                        }
                        .font(ImprovingFont.caption(10))
                        .foregroundColor(BevelColors.skyBlue)
                    }
                    if showExtendedBatteryReport {
                        Text(rep)
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundColor(BevelColors.textSecondary)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(9)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(BevelColors.cardSubtle))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(BevelColors.cardBorder, lineWidth: 0.6))
            }
        }
        .padding(.top, 4)
    }
}

private struct WhoopOpticalPpgMonitorSheet: View {
    @Environment(\.dismiss) private var dismiss
    var store: ImprovingStore
    var telemetry: LiveBleTelemetryState

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    // Live oscilloscope card
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(telemetry.isLiveOpticalStreaming ? BevelColors.emeraldEnd : BevelColors.textMuted)
                                    .frame(width: 8, height: 8)
                                Text(telemetry.isLiveOpticalStreaming ? "FLUJO ÓPTICO PPG · ~437 Hz" : "MONITOR ÓPTICO DETENIDO")
                                    .font(ImprovingFont.microLabel(10))
                                    .foregroundColor(telemetry.isLiveOpticalStreaming ? BevelColors.emeraldEnd : BevelColors.textMuted)
                            }
                            Spacer()
                            Text("\(telemetry.liveOpticalPacketsCount) paq.")
                                .font(ImprovingFont.microLabel(10))
                                .monospacedDigit()
                                .foregroundColor(BevelColors.textMuted)
                        }

                        ZStack {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(Color.black.opacity(0.88))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .strokeBorder(BevelColors.emeraldEnd.opacity(0.28), lineWidth: 1)
                                )

                            Canvas { context, size in
                                // Subtle diagnostic grid
                                let rows = 4
                                let cols = 6
                                for r in 1..<rows {
                                    let y = size.height * CGFloat(r) / CGFloat(rows)
                                    var p = Path()
                                    p.move(to: CGPoint(x: 0, y: y))
                                    p.addLine(to: CGPoint(x: size.width, y: y))
                                    context.stroke(p, with: .color(.white.opacity(0.06)), lineWidth: 0.8)
                                }
                                for c in 1..<cols {
                                    let x = size.width * CGFloat(c) / CGFloat(cols)
                                    var p = Path()
                                    p.move(to: CGPoint(x: x, y: 0))
                                    p.addLine(to: CGPoint(x: x, y: size.height))
                                    context.stroke(p, with: .color(.white.opacity(0.06)), lineWidth: 0.8)
                                }

                                let pts = telemetry.liveOpticalWaveform
                                guard pts.count >= 2 else { return }
                                let midY = size.height * 0.5
                                let amp = size.height * 0.40
                                let stepX = size.width / CGFloat(max(pts.count - 1, 1))
                                var path = Path()
                                for (idx, v) in pts.enumerated() {
                                    let x = CGFloat(idx) * stepX
                                    let y = midY - CGFloat(v) * amp
                                    if idx == 0 {
                                        path.move(to: CGPoint(x: x, y: y))
                                    } else {
                                        path.addLine(to: CGPoint(x: x, y: y))
                                    }
                                }
                                context.stroke(
                                    path,
                                    with: .color(BevelColors.emeraldEnd.opacity(0.28)),
                                    style: StrokeStyle(lineWidth: 5.5, lineCap: .round, lineJoin: .round)
                                )
                                context.stroke(
                                    path,
                                    with: .color(BevelColors.greenPrimary),
                                    style: StrokeStyle(lineWidth: 2.0, lineCap: .round, lineJoin: .round)
                                )
                            }
                            .padding(.vertical, 10)
                            .padding(.horizontal, 6)

                            if telemetry.liveOpticalWaveform.count < 2 {
                                VStack(spacing: 6) {
                                    Image(systemName: "waveform.path.ecg")
                                        .font(.system(size: 24))
                                        .foregroundColor(BevelColors.emeraldEnd.opacity(0.7))
                                    Text(telemetry.isLiveOpticalStreaming ? "Esperando paquetes PPG (variante 1921)…" : "Pulsa «Iniciar» para ver tu pulso óptico crudo")
                                        .font(ImprovingFont.caption(11.5))
                                        .foregroundColor(.white.opacity(0.72))
                                        .multilineTextAlignment(.center)
                                }
                                .padding()
                            }
                        }
                        .frame(height: 190)

                        HStack(spacing: 8) {
                            Image(systemName: telemetry.liveOpticalPulseDetected ? "checkmark.seal.fill" : "exclamationmark.circle.fill")
                                .font(.system(size: 12))
                                .foregroundColor(telemetry.liveOpticalPulseDetected ? BevelColors.emeraldEnd : BevelColors.amberStart)
                            Text(telemetry.liveOpticalPulseDetected ? "Contacto óptico válido · pulso arterial detectado" : "Sin pulso claro aún · ajusta la correa sobre la piel")
                                .font(ImprovingFont.caption(11.5))
                                .foregroundColor(BevelColors.textSecondary)
                        }
                    }
                    .padding(14)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(BevelColors.card))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(BevelColors.cardBorder, lineWidth: 0.7))

                    // Live PPG metrics grid
                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                        opticalMetricTile(
                            title: "PULSO PPG",
                            value: telemetry.liveOpticalEstimatedBpm.map { "\($0) ppm" } ?? (telemetry.liveHrBpm.map { "\($0) ppm" } ?? "--"),
                            accent: BevelColors.coralHigh
                        )
                        opticalMetricTile(
                            title: "PERFUSIÓN",
                            value: "\(telemetry.liveOpticalPerfusionPct) %",
                            accent: BevelColors.emeraldEnd
                        )
                        opticalMetricTile(
                            title: "CALIDAD SEÑAL",
                            value: "\(telemetry.liveOpticalQualityPct) %",
                            accent: BevelColors.skyBlue
                        )
                        opticalMetricTile(
                            title: "MODULACIÓN RESP.",
                            value: telemetry.liveOpticalRespRpm.map { String(format: "%.1f rpm", locale: Locale(identifier: "es_ES"), $0) } ?? "--",
                            accent: BevelColors.periwinkleStart
                        )
                    }

                    // Start / Stop control
                    Button {
                        AppHaptics.lightImpact()
                        if telemetry.isLiveOpticalStreaming {
                            store.stopWhoopOpticalMonitor()
                        } else {
                            store.startWhoopOpticalMonitor()
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: telemetry.isLiveOpticalStreaming ? "stop.circle.fill" : "play.circle.fill")
                            Text(telemetry.isLiveOpticalStreaming ? "Detener monitor óptico" : "Iniciar monitor óptico (437 Hz)")
                        }
                        .font(ImprovingFont.caption(13.5))
                        .fontWeight(.bold)
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(
                            Capsule().fill(telemetry.isLiveOpticalStreaming ? BevelColors.coralHigh : BevelColors.emeraldEnd)
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(!store.whoopConnected || telemetry.isOffloadingHistory)

                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "battery.75percent")
                            .font(.system(size: 12))
                            .foregroundColor(BevelColors.amberStart)
                            .padding(.top, 1)
                        Text("El flujo óptico crudo (~437 Hz, 419 muestras/paq.) se desactiva automáticamente al cerrar esta pantalla, pasar a segundo plano o iniciar un entreno VBT para proteger la batería y la memoria flash de la WHOOP 4.0.")
                            .font(ImprovingFont.caption(11))
                            .foregroundColor(BevelColors.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(11)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(BevelColors.amberSoftBg))
                }
                .padding(16)
            }
            .background(BevelColors.canvas.ignoresSafeArea())
            .navigationTitle("Monitor Óptico PPG")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cerrar") {
                        store.stopWhoopOpticalMonitor()
                        dismiss()
                    }
                }
            }
            .onAppear {
                if store.whoopConnected && !telemetry.isOffloadingHistory && !telemetry.isLiveOpticalStreaming {
                    store.startWhoopOpticalMonitor()
                }
            }
            .onDisappear {
                store.stopWhoopOpticalMonitor()
            }
        }
    }

    private func opticalMetricTile(title: String, value: String, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(ImprovingFont.microLabel(9.5))
                .foregroundColor(BevelColors.textMuted)
            Text(value)
                .font(ImprovingFont.metricTile(19))
                .monospacedDigit()
                .foregroundColor(accent)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(BevelColors.card))
        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(BevelColors.cardBorder, lineWidth: 0.7))
    }
}

private struct WhoopRenameStrapSheet: View {
    @Environment(\.dismiss) private var dismiss
    let currentName: String
    @Binding var draft: String
    @Binding var showConfirmAlert: Bool
    let onConfirmRename: (String) -> Void

    private var trimmedDraft: String {
        draft.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var utf8Bytes: Int {
        trimmedDraft.utf8.count
    }

    private var isValidName: Bool {
        !trimmedDraft.isEmpty && utf8Bytes <= WhoopCommand.maxAdvertisingNameBytes
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                Text("Nombre actual: \(currentName)")
                    .font(ImprovingFont.caption(12))
                    .foregroundColor(BevelColors.textSecondary)

                VStack(alignment: .leading, spacing: 6) {
                    TextField("Ej. WHOOP Aitor", text: $draft)
                        .textFieldStyle(.roundedBorder)
                        .autocorrectionDisabled()

                    HStack {
                        Text("Máximo \(WhoopCommand.maxAdvertisingNameBytes) bytes UTF-8.")
                            .font(ImprovingFont.caption(10.5))
                            .foregroundColor(BevelColors.textMuted)
                        Spacer()
                        Text("\(utf8Bytes)/\(WhoopCommand.maxAdvertisingNameBytes) B")
                            .font(ImprovingFont.microLabel(10))
                            .monospacedDigit()
                            .foregroundColor(utf8Bytes > WhoopCommand.maxAdvertisingNameBytes ? BevelColors.coralHigh : BevelColors.textSecondary)
                    }
                }

                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 12))
                        .foregroundColor(BevelColors.amberStart)
                        .padding(.top, 1)
                    Text("WHOOP 4.0 se reiniciará unos segundos para aplicar el nuevo nombre de anuncio Bluetooth (cmd 77) y volverá a conectarse automáticamente.")
                        .font(ImprovingFont.caption(11))
                        .foregroundColor(BevelColors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(BevelColors.amberSoftBg))

                Spacer()

                Button {
                    showConfirmAlert = true
                } label: {
                    Text("Aplicar nuevo nombre BLE")
                        .font(ImprovingFont.caption(13.5))
                        .fontWeight(.bold)
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Capsule().fill(isValidName ? BevelColors.emeraldEnd : BevelColors.textMuted))
                }
                .buttonStyle(.plain)
                .disabled(!isValidName)
            }
            .padding(16)
            .background(BevelColors.canvas.ignoresSafeArea())
            .navigationTitle("Renombrar WHOOP 4.0")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancelar") { dismiss() }
                }
            }
            .alert("¿Renombrar pulsera a «\(trimmedDraft)»?", isPresented: $showConfirmAlert) {
                Button("Cancelar", role: .cancel) {}
                Button("Renombrar y reiniciar") {
                    onConfirmRename(trimmedDraft)
                }
            } message: {
                Text("La WHOOP 4.0 aplicará el nombre mediante el comando 77, se reiniciará brevemente y reconectará sola.")
            }
        }
    }
}

// MARK: - Amazfit Helio Strap Hub Card & Summary Chip

struct HelioSettingsSummaryChip: View {
    var telemetry: HelioLiveTelemetryState
    let isConnected: Bool
    let onTap: () -> Void

    var body: some View {
        let bpm = telemetry.liveHrBpm
        let isCharging = isConnected && (telemetry.directBatteryCharging == true)
        Button(action: onTap) {
            HStack(spacing: 4) {
                if telemetry.isSyncingDirectHistory {
                    ProgressView()
                        .scaleEffect(0.55)
                        .frame(width: 9, height: 9)
                } else if isCharging {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundColor(BevelColors.emeraldEnd)
                } else {
                    Circle()
                        .fill(isConnected ? BevelColors.emeraldEnd : BevelColors.skyBlue)
                        .frame(width: 6.5, height: 6.5)
                }
                if telemetry.isSyncingDirectHistory {
                    Text("Helio sync")
                        .font(ImprovingFont.caption(11))
                        .fontWeight(.semibold)
                        .foregroundColor(BevelColors.skyBlue)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                } else if isCharging {
                    Text(telemetry.batteryPercent.map { "Helio \($0)%" } ?? "Cargando")
                        .font(ImprovingFont.caption(11))
                        .fontWeight(.semibold)
                        .monospacedDigit()
                        .foregroundColor(BevelColors.emeraldEnd)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                } else if isConnected, let bpm {
                    Text("Helio \(bpm)♥")
                        .font(ImprovingFont.caption(11))
                        .fontWeight(.semibold)
                        .monospacedDigit()
                        .foregroundColor(BevelColors.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                } else if isConnected, telemetry.hrServiceMissing {
                    Text("Helio · Sin FC")
                        .font(ImprovingFont.caption(11))
                        .fontWeight(.semibold)
                        .foregroundColor(BevelColors.amberStart)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                } else if isConnected, let batt = telemetry.batteryPercent {
                    Text("Helio \(batt)%")
                        .font(ImprovingFont.caption(11))
                        .fontWeight(.semibold)
                        .monospacedDigit()
                        .foregroundColor(BevelColors.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                } else {
                    Text(isConnected ? "Helio ✓" : (telemetry.hasAuthKey ? "Helio 0xFEE0" : "Helio Salud"))
                        .font(ImprovingFont.caption(11))
                        .fontWeight(.semibold)
                        .foregroundColor(BevelColors.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 9).fill(
                    isCharging ? BevelColors.emeraldEnd.opacity(0.14) : BevelColors.cardSubtle
                )
            )
        }
        .buttonStyle(.plain)
    }
}

struct HelioStrapHubCard: View {
    var store: ImprovingStore
    var telemetry: HelioLiveTelemetryState

    @State private var showSetupGuide: Bool = false
    @State private var showBleLogs: Bool = false
    @State private var showVagalSheet: Bool = false
    @State private var showCardioCoachSheet: Bool = false
    @State private var showOrthostaticSheet: Bool = false
    @State private var diagnosticCopied: Bool = false
    @State private var showAuthKeyEditor: Bool = false
    @State private var authKeyDraft: String = ""
    @State private var authKeyFeedback: String? = nil
    @State private var authKeyFeedbackError: Bool = false
    @State private var showZeppLoginSheet: Bool = false
    @State private var showZeppImporter: Bool = false
    @State private var showRebootConfirm: Bool = false

    private var statusBadgeColor: Color {
        switch telemetry.connectionState {
        case .connected: return BevelColors.emeraldEnd
        case .scanning, .connecting, .reconnecting: return BevelColors.skyBlue
        case .bluetoothOff, .unauthorized: return BevelColors.coralHigh
        case .idle:
            return store.latestHelioHealthKitSyncDate != nil ? BevelColors.emeraldEnd : BevelColors.textMuted
        }
    }

    private var statusBadgeText: String {
        if telemetry.connectionState == .idle, store.latestHelioHealthKitSyncDate != nil {
            return "Zepp / Salud ✓"
        }
        return telemetry.connectionState.spanishLabel
    }

    var body: some View {
        let isScanning = (telemetry.connectionState == .scanning)
        let isConnecting = (telemetry.connectionState == .connecting || telemetry.connectionState == .reconnecting)
        let isConnected = (telemetry.connectionState == .connected)

        BevelCard {
            VStack(alignment: .leading, spacing: 12) {
                // Header
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(BevelColors.skyBlue.opacity(0.16))
                            .frame(width: 38, height: 38)
                        Image(systemName: "waveform.path.ecg")
                            .font(.system(size: 17, weight: .bold))
                            .foregroundColor(BevelColors.skyBlue)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(telemetry.deviceName)
                                .font(ImprovingFont.cardTitle(15))
                                .foregroundColor(BevelColors.textPrimary)
                                .lineLimit(1)
                            if telemetry.isChannelAuthenticated {
                                Text("0xFEE0")
                                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                                    .foregroundColor(BevelColors.emeraldEnd)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1.5)
                                    .background(Capsule().fill(BevelColors.greenSoftBg))
                            }
                        }
                        Text(
                            telemetry.isChannelAuthenticated
                                ? "Modo Directo cifrado · VFC RMSSD, sueño, estrés y entrenos"
                                : "BLE directo (0x180D / 0xFEE0) + sincronización Zepp → Apple Salud"
                        )
                            .font(ImprovingFont.caption(11))
                            .foregroundColor(BevelColors.textSecondary)
                            .lineLimit(2)
                    }

                    Spacer(minLength: 4)

                    HStack(spacing: 5) {
                        Circle()
                            .fill(statusBadgeColor)
                            .frame(width: 7, height: 7)
                        Text(statusBadgeText)
                            .font(ImprovingFont.caption(11))
                            .fontWeight(.semibold)
                            .foregroundColor(statusBadgeColor)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(statusBadgeColor.opacity(0.13)))
                }

                // Missing Heart Rate Push warning when connected to Helio via Huami/DIS without 0x180D enabled in Zepp
                if isConnected && telemetry.hrServiceMissing {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(BevelColors.amberStart)
                            .padding(.top, 1)
                        Text("Pulsera conectada sin transmisión de FC (0x180D). Abre Zepp → Amazfit Helio Strap → Monitorización de salud y activa «Empuje de frecuencia cardíaca».")
                            .font(ImprovingFont.caption(11))
                            .foregroundColor(BevelColors.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(BevelColors.amberSoftBg))
                } else if !isConnected, let reason = telemetry.lastDisconnectReason, !reason.isEmpty {
                    HStack(spacing: 6) {
                        Image(systemName: "info.circle.fill")
                            .font(.system(size: 11.5))
                            .foregroundColor(BevelColors.amberStart)
                        Text(reason)
                            .font(ImprovingFont.caption(11))
                            .foregroundColor(BevelColors.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                // Live Telemetry Strip (when connected via BLE or synced via Zepp HealthKit)
                if isConnected || store.latestHelioHealthKitSyncDate != nil || telemetry.lastDirectSyncDate != nil {
                    let isCharging = (telemetry.directBatteryCharging == true)
                    let battValueStr: String = {
                        if let pct = telemetry.batteryPercent {
                            return isCharging ? "⚡ \(pct)%" : "\(pct)%"
                        }
                        return isCharging ? "⚡ Carg." : "--"
                    }()
                    let thirdTitle = (isConnected && (telemetry.directRealtimeSteps ?? 0) > 0) ? "PASOS HOY" : (telemetry.isChannelAuthenticated ? "ÚLT. SYNC" : "APPLE SALUD")
                    let thirdValue: String = {
                        if isConnected, let st = telemetry.directRealtimeSteps, st > 0 {
                            return st.formatted(.number.grouping(.automatic))
                        }
                        if let dt = telemetry.lastDirectSyncDate {
                            return AppFormatters.hhmm.string(from: dt)
                        }
                        return store.latestHelioHealthKitSyncDate.map { AppFormatters.hhmm.string(from: $0) } ?? "Sin Zepp"
                    }()
                    let thirdIcon = (isConnected && (telemetry.directRealtimeSteps ?? 0) > 0) ? "figure.walk" : (telemetry.isChannelAuthenticated ? "arrow.triangle.2.circlepath" : "heart.text.square.fill")
                    HStack(spacing: 8) {
                        helioStatPill(
                            title: "FC EN DIRECTO",
                            value: telemetry.liveHrBpm.map { "\($0) ppm" } ?? (telemetry.skinContactLost ? "Sin contacto" : (telemetry.hrServiceMissing ? "Sin 0x180D" : "--")),
                            icon: "heart.fill",
                            tint: telemetry.liveHrBpm != nil ? BevelColors.coralHigh : BevelColors.textMuted
                        )
                        helioStatPill(
                            title: isCharging ? "CARGANDO" : "BATERÍA BLE",
                            value: battValueStr,
                            icon: isCharging ? "battery.100.bolt" : "battery.75",
                            tint: isCharging ? BevelColors.emeraldEnd : ((telemetry.batteryPercent ?? 100) <= 20 ? BevelColors.coralHigh : BevelColors.emeraldEnd)
                        )
                        helioStatPill(
                            title: thirdTitle,
                            value: thirdValue,
                            icon: thirdIcon,
                            tint: (telemetry.directRealtimeSteps ?? 0) > 0 || telemetry.lastDirectSyncDate != nil || store.latestHelioHealthKitSyncDate != nil ? BevelColors.skyBlue : BevelColors.textMuted
                        )
                    }
                }

                if telemetry.modelNumber != nil || telemetry.firmwareRevision != nil || telemetry.serialNumber != nil || telemetry.manufacturerName != nil {
                    HStack(spacing: 8) {
                        if let m = telemetry.modelNumber {
                            Text("Modelo: \(m)")
                        }
                        if let fw = telemetry.firmwareRevision {
                            Text("FW: \(fw)")
                        }
                        if let sn = telemetry.serialNumber {
                            Text("S/N: \(sn)")
                        }
                        if let mfg = telemetry.manufacturerName {
                            Text(mfg)
                        }
                    }
                    .font(ImprovingFont.caption(10.5))
                    .foregroundColor(BevelColors.textMuted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                }

                // Action Buttons
                HStack(spacing: 8) {
                    if isConnected {
                        Button {
                            AppHaptics.lightImpact()
                            store.disconnectHelioStrap()
                        } label: {
                            Label("Desconectar", systemImage: "bolt.slash.fill")
                                .font(ImprovingFont.caption(12.5))
                                .fontWeight(.semibold)
                                .foregroundColor(BevelColors.textPrimary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(BevelColors.cardSubtle))
                        }
                        .buttonStyle(.plain)
                    } else if isConnecting {
                        Button {
                            AppHaptics.lightImpact()
                            store.disconnectHelioStrap()
                        } label: {
                            HStack(spacing: 6) {
                                ProgressView().scaleEffect(0.75)
                                Text("\(telemetry.connectionState.spanishLabel) · Cancelar")
                                    .font(ImprovingFont.caption(12))
                                    .fontWeight(.semibold)
                            }
                            .foregroundColor(BevelColors.skyBlue)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(BevelColors.skyBlue.opacity(0.14)))
                        }
                        .buttonStyle(.plain)
                    } else if isScanning {
                        Button {
                            AppHaptics.lightImpact()
                            store.stopHelioScan()
                        } label: {
                            HStack(spacing: 6) {
                                ProgressView().scaleEffect(0.75)
                                Text("Detener búsqueda")
                                    .font(ImprovingFont.caption(12.5))
                                    .fontWeight(.semibold)
                            }
                            .foregroundColor(BevelColors.skyBlue)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(BevelColors.skyBlue.opacity(0.14)))
                        }
                        .buttonStyle(.plain)
                    } else {
                        if store.helioHasSavedStrap {
                            Button {
                                AppHaptics.lightImpact()
                                store.reconnectHelioStrap()
                            } label: {
                                Label("Reconectar", systemImage: "arrow.triangle.2.circlepath")
                                    .font(ImprovingFont.caption(12.5))
                                    .fontWeight(.bold)
                                    .foregroundColor(.white)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                    .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(BevelColors.emeraldEnd))
                            }
                            .buttonStyle(.plain)
                        }

                        Button {
                            AppHaptics.lightImpact()
                            store.scanForHelioStrap()
                        } label: {
                            Label(store.helioHasSavedStrap ? "Buscar" : "Buscar Helio Strap", systemImage: "dot.radiowaves.left.and.right")
                                .font(ImprovingFont.caption(12.5))
                                .fontWeight(.bold)
                                .foregroundColor(store.helioHasSavedStrap ? BevelColors.skyBlue : .white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(
                                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                                        .fill(store.helioHasSavedStrap ? BevelColors.skyBlue.opacity(0.14) : BevelColors.skyBlue)
                                )
                        }
                        .buttonStyle(.plain)
                    }

                    if store.helioHasSavedStrap {
                        Button {
                            AppHaptics.lightImpact()
                            store.forgetHelioStrap()
                        } label: {
                            Image(systemName: "trash")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(BevelColors.coralHigh)
                                .frame(width: 40, height: 38)
                                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(BevelColors.coralHigh.opacity(0.12)))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Olvidar Helio Strap guardada")
                    }
                }

                // Discovered Peripherals Picker
                if !isConnected && !telemetry.discoveredDevices.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("DISPOSITIVOS DETECTADOS")
                            .font(ImprovingFont.microLabel(9.5))
                            .foregroundColor(BevelColors.textMuted)
                        ForEach(telemetry.discoveredDevices) { dev in
                            Button {
                                AppHaptics.lightImpact()
                                store.connectHelioStrap(id: dev.id)
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: dev.isLikelyHelio ? "waveform.path.ecg.rectangle.fill" : "heart.circle.fill")
                                        .font(.system(size: 15))
                                        .foregroundColor(dev.isLikelyHelio ? BevelColors.emeraldEnd : BevelColors.skyBlue)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(dev.name)
                                            .font(ImprovingFont.caption(12.5))
                                            .fontWeight(.semibold)
                                            .foregroundColor(BevelColors.textPrimary)
                                        Text(dev.isSystemConnected ? "Ya enlazada con iOS · tocar para conectar" : "Señal \(dev.rssi) dBm")
                                            .font(ImprovingFont.caption(10.5))
                                            .foregroundColor(BevelColors.textSecondary)
                                    }
                                    Spacer()
                                    Text("Conectar")
                                        .font(ImprovingFont.caption(11))
                                        .fontWeight(.bold)
                                        .foregroundColor(BevelColors.skyBlue)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(BevelColors.cardSubtle))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                // Smart Light-Sleep Alarm powered by Helio Strap BLE + ANCS / 0x1802 Wrist Vibration
                VStack(alignment: .leading, spacing: 8) {
                    let alarmCfg = store.currentWatchAlarmConfig
                    let winStartLabel: String = {
                        let tot = (alarmCfg.targetHour * 60 + alarmCfg.targetMinute - alarmCfg.effectiveWindowMinutes + 1440) % 1440
                        return String(format: "%02d:%02d", tot / 60, tot % 60)
                    }()
                    let targetLabel = String(format: "%02d:%02d", alarmCfg.targetHour, alarmCfg.targetMinute)

                    Toggle(isOn: Binding(
                        get: { store.notificationSettings.helioSmartAlarmEnabled },
                        set: { store.setHelioSmartAlarmEnabled($0) }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 5) {
                                Image(systemName: "alarm.waves.left.and.right.fill")
                                    .font(.system(size: 11.5, weight: .bold))
                                    .foregroundColor(BevelColors.amberStart)
                                Text("Alarma inteligente por sueño ligero")
                                    .font(ImprovingFont.caption(12.5))
                                    .fontWeight(.semibold)
                                    .foregroundColor(BevelColors.textPrimary)
                            }
                            Text(
                                store.smartAlarmEnabled
                                    ? "Ventana \(winStartLabel)–\(targetLabel) · \(alarmCfg.mode.title) (\(telemetry.supportsDirectBleAlert ? "BLE 0x1802 + ANCS" : "iPhone + ANCS Zepp"))"
                                    : "Activa «Alarma de despertar» en Notificaciones para usarla con Helio"
                            )
                            .font(ImprovingFont.caption(10.5))
                            .monospacedDigit()
                            .foregroundColor(BevelColors.textSecondary)
                        }
                    }
                    .tint(BevelColors.emeraldEnd)

                    HStack(spacing: 8) {
                        Button {
                            AppHaptics.lightImpact()
                            store.testHelioAlarmVibration()
                        } label: {
                            Label("Probar vibración en Helio", systemImage: "bell.and.waves.left.and.right.fill")
                                .font(ImprovingFont.caption(11.5))
                                .fontWeight(.semibold)
                                .foregroundColor(BevelColors.skyBlue)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6.5)
                                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(BevelColors.skyBlue.opacity(0.14)))
                        }
                        .buttonStyle(.plain)
                        Spacer()
                    }

                    if let nativeAlarm = telemetry.nativeAlarms.first(where: { $0.index == 0 && $0.enabled }) {
                        HStack(spacing: 5) {
                            Image(systemName: "checkmark.seal.fill")
                                .font(.system(size: 10.5, weight: .bold))
                                .foregroundColor(BevelColors.emeraldEnd)
                            Text(String(format: "Alarma nativa guardada en firmware Helio · %02d:%02d%@", nativeAlarm.hour, nativeAlarm.minute, nativeAlarm.smart ? " (Smart Wake)" : ""))
                                .font(ImprovingFont.caption(10.5))
                                .fontWeight(.semibold)
                                .monospacedDigit()
                                .foregroundColor(BevelColors.emeraldEnd)
                        }
                    }

                    Text("Para que vibre en la muñeca al detectar sueño ligero, activa Improving en Zepp → Amazfit Helio Strap → Notificaciones → Alertas de apps. Improving además programa automáticamente una alarma local de respaldo en tu iPhone a la hora límite por si se pierde el Bluetooth.")
                        .font(ImprovingFont.caption(10))
                        .foregroundColor(BevelColors.textMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(BevelColors.cardSubtle))

                // Wear Placement (Wrist vs Bicep) + Auto-Workout Detection Toggle
                VStack(alignment: .leading, spacing: 9) {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Colocación de la pulsera")
                                .font(ImprovingFont.caption(12))
                                .fontWeight(.semibold)
                                .foregroundColor(BevelColors.textPrimary)
                            Text(telemetry.placementIsBicep ? "Bíceps · detección de entrenos adaptada a menos pasos" : "Muñeca · cadencia y detección estándar")
                                .font(ImprovingFont.caption(10))
                                .foregroundColor(BevelColors.textMuted)
                        }
                        Spacer(minLength: 6)
                        Picker("Colocación", selection: Binding(
                            get: { telemetry.placementIsBicep },
                            set: { store.setHelioPlacementIsBicep($0) }
                        )) {
                            Text("Muñeca").tag(false)
                            Text("Bíceps").tag(true)
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 148)
                    }

                    Divider().background(BevelColors.divider)

                    Toggle(isOn: Binding(
                        get: { store.notificationSettings.autoHelioWorkoutDetectionEnabled },
                        set: { store.setAutoHelioWorkoutDetectionEnabled($0) }
                    )) {
                        VStack(alignment: .leading, spacing: 1.5) {
                            Text("Detectar entrenos automáticamente (Helio)")
                                .font(ImprovingFont.caption(12))
                                .fontWeight(.semibold)
                                .foregroundColor(BevelColors.textPrimary)
                            Text("Identifica sesiones continuas ≥ 12 min de cardio o fuerza desde la FC de tu Helio Strap (sin duplicar entrenos manuales).")
                                .font(ImprovingFont.caption(10))
                                .foregroundColor(BevelColors.textMuted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .tint(BevelColors.emeraldEnd)
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(BevelColors.cardSubtle.opacity(0.8)))

                // Direct Encrypted History Sync (Zepp OS v2 · 0xFEE0 + Auth Key -> Full Overnight HRV RMSSD, Sleep, SpO2, Temp)
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .center, spacing: 6) {
                        Image(systemName: telemetry.isChannelAuthenticated ? "lock.shield.fill" : "key.fill")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(telemetry.isChannelAuthenticated ? BevelColors.emeraldEnd : BevelColors.skyBlue)
                        Text("MODO DIRECTO COMPLETO · VFC NOCTURNA")
                            .font(ImprovingFont.microLabel(9.5))
                            .foregroundColor(BevelColors.textMuted)
                        Spacer(minLength: 4)
                        if telemetry.isChannelAuthenticated {
                            Text("Autenticada ✓")
                                .font(ImprovingFont.microLabel(9.5))
                                .foregroundColor(BevelColors.emeraldEnd)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(Capsule().fill(BevelColors.greenSoftBg))
                        } else if telemetry.hasAuthKey {
                            Text(telemetry.authKeyMasked ?? "Guardada")
                                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                .foregroundColor(BevelColors.skyBlue)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(Capsule().fill(BevelColors.skyBlue.opacity(0.14)))
                        }
                    }

                    if let authErr = telemetry.authErrorMessage, !authErr.isEmpty {
                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.system(size: 11.5))
                                .foregroundColor(BevelColors.coralHigh)
                                .padding(.top, 1)
                            Text(authErr)
                                .font(ImprovingFont.caption(10.5))
                                .foregroundColor(BevelColors.coralHigh)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    if telemetry.hasAuthKey {
                        if !telemetry.isChannelAuthenticated {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(spacing: 5) {
                                    Image(systemName: "checklist")
                                        .font(.system(size: 11, weight: .bold))
                                        .foregroundColor(BevelColors.skyBlue)
                                    Text("PROGRESO MODO DIRECTO (3 PASOS)")
                                        .font(ImprovingFont.microLabel(9))
                                        .foregroundColor(BevelColors.skyBlue)
                                }
                                Label("1. Auth Key guardada en Keychain ✓", systemImage: "checkmark.circle.fill")
                                    .font(ImprovingFont.caption(10.5))
                                    .foregroundColor(BevelColors.emeraldEnd)
                                Label("2. Desactiva Bluetooth de la app Zepp en Ajustes de iOS", systemImage: isConnected ? "exclamationmark.circle.fill" : "circle")
                                    .font(ImprovingFont.caption(10.5))
                                    .foregroundColor(BevelColors.textSecondary)
                                Label("3. Conecta Helio aquí para autenticar 0xFEE0", systemImage: isConnected ? "dot.radiowaves.left.and.right" : "circle")
                                    .font(ImprovingFont.caption(10.5))
                                    .foregroundColor(BevelColors.textSecondary)

                                Button {
                                    AppHaptics.lightImpact()
                                    if let url = URL(string: UIApplication.openSettingsURLString) {
                                        UIApplication.shared.open(url)
                                    }
                                } label: {
                                    Label("Abrir Ajustes de iOS", systemImage: "gearshape.fill")
                                        .font(ImprovingFont.caption(11))
                                        .fontWeight(.semibold)
                                        .foregroundColor(BevelColors.skyBlue)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(BevelColors.skyBlue.opacity(0.14)))
                                }
                                .buttonStyle(.plain)
                                .padding(.top, 2)
                            }
                            .padding(9)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(BevelColors.card))
                        }

                        if telemetry.isSyncingDirectHistory {
                            HStack(spacing: 8) {
                                ProgressView().scaleEffect(0.75)
                                Text(telemetry.directSyncStatusText ?? "Descargando historial desde la pulsera…")
                                    .font(ImprovingFont.caption(11))
                                    .foregroundColor(BevelColors.skyBlue)
                                    .lineLimit(1)
                            }
                            .padding(.vertical, 2)
                        } else {
                            let lastSyncTxt: String = {
                                if let dt = telemetry.lastDirectSyncDate {
                                    return "Última descarga directa: \(AppFormatters.hhmmString(from: dt))"
                                }
                                if telemetry.isChannelAuthenticated {
                                    return "Canal cifrado listo (VFC RMSSD completa, sueño, SpO₂, FR, temperatura y vibración)."
                                }
                                return "Auth Key \(telemetry.authKeyMasked ?? "") lista en Keychain. Desactiva Bluetooth de Zepp en Ajustes de iOS y conecta aquí."
                            }()
                            Text(lastSyncTxt)
                                .font(ImprovingFont.caption(10.5))
                                .foregroundColor(BevelColors.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        HStack(spacing: 7) {
                            Button {
                                AppHaptics.lightImpact()
                                store.syncHelioDirectHistoryNow(fullResync: false)
                            } label: {
                                Label("Sincronizar ahora", systemImage: "arrow.down.circle.fill")
                                    .font(ImprovingFont.caption(11.5))
                                    .fontWeight(.semibold)
                                    .foregroundColor(telemetry.isChannelAuthenticated && !telemetry.isSyncingDirectHistory ? .white : BevelColors.textMuted)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 8)
                                    .background(
                                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                                            .fill(telemetry.isChannelAuthenticated && !telemetry.isSyncingDirectHistory ? BevelColors.emeraldEnd : BevelColors.cardSubtle)
                                    )
                            }
                            .buttonStyle(.plain)
                            .disabled(!telemetry.isChannelAuthenticated || telemetry.isSyncingDirectHistory)

                            Button {
                                AppHaptics.lightImpact()
                                store.syncHelioDirectHistoryNow(fullResync: true)
                            } label: {
                                Text("14 días")
                                    .font(ImprovingFont.caption(11))
                                    .fontWeight(.semibold)
                                    .foregroundColor(telemetry.isChannelAuthenticated && !telemetry.isSyncingDirectHistory ? BevelColors.skyBlue : BevelColors.textMuted)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 8)
                                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(BevelColors.cardSubtle))
                            }
                            .buttonStyle(.plain)
                            .disabled(!telemetry.isChannelAuthenticated || telemetry.isSyncingDirectHistory)

                            Button {
                                AppHaptics.lightImpact()
                                withAnimation(.easeInOut(duration: 0.2)) { showAuthKeyEditor.toggle() }
                            } label: {
                                Image(systemName: "key")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(BevelColors.textSecondary)
                                    .padding(8)
                                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(BevelColors.cardSubtle))
                            }
                            .buttonStyle(.plain)

                            Button {
                                AppHaptics.lightImpact()
                                store.deleteHelioAuthKey()
                                authKeyFeedback = "Auth Key eliminada. Modo Zepp / Salud activo."
                                authKeyFeedbackError = false
                                showAuthKeyEditor = false
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(BevelColors.coralHigh)
                                    .padding(8)
                                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(BevelColors.coralHigh.opacity(0.12)))
                            }
                            .buttonStyle(.plain)
                        }
                    } else {
                        Text("Desbloquea toda la curva nocturna de VFC RMSSD, fases de sueño, estrés nativo, SpO₂, respiración, temperatura de piel y entrenos automáticos sin el límite de 3 muestras de Zepp.")
                            .font(ImprovingFont.caption(10.5))
                            .foregroundColor(BevelColors.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)

                        Button {
                            AppHaptics.lightImpact()
                            showZeppLoginSheet = true
                        } label: {
                            Label("Conectar cuenta Zepp (1 paso)", systemImage: "person.badge.key.fill")
                                .font(ImprovingFont.caption(12))
                                .fontWeight(.bold)
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9.5)
                                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(BevelColors.emeraldEnd))
                        }
                        .buttonStyle(.plain)

                        Button {
                            AppHaptics.lightImpact()
                            withAnimation(.easeInOut(duration: 0.2)) { showAuthKeyEditor.toggle() }
                        } label: {
                            Label(showAuthKeyEditor ? "Ocultar clave manual" : "Introducir Auth Key manual (32 hex)", systemImage: "key.fill")
                                .font(ImprovingFont.caption(11))
                                .fontWeight(.semibold)
                                .foregroundColor(BevelColors.skyBlue)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 7.5)
                                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(BevelColors.skyBlue.opacity(0.14)))
                        }
                        .buttonStyle(.plain)
                    }

                    if showAuthKeyEditor {
                        VStack(alignment: .leading, spacing: 7) {
                            if telemetry.hasAuthKey {
                                Button {
                                    AppHaptics.lightImpact()
                                    showZeppLoginSheet = true
                                } label: {
                                    Label("Re-extraer clave con cuenta Zepp (1 paso)", systemImage: "person.badge.key.fill")
                                        .font(ImprovingFont.caption(11.5))
                                        .fontWeight(.semibold)
                                        .foregroundColor(BevelColors.emeraldEnd)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 7.5)
                                        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(BevelColors.greenSoftBg))
                                }
                                .buttonStyle(.plain)
                            }
                            SecureField("Pega tu Auth Key (32 caracteres hex)", text: $authKeyDraft)
                                .font(.system(size: 12, design: .monospaced))
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled(true)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(BevelColors.card))
                                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(BevelColors.glassChromeBorder, lineWidth: 0.8))

                            Button {
                                AppHaptics.lightImpact()
                                let res = store.saveHelioAuthKey(authKeyDraft)
                                authKeyFeedback = res.message
                                authKeyFeedbackError = !res.ok
                                if res.ok {
                                    authKeyDraft = ""
                                    showAuthKeyEditor = false
                                }
                            } label: {
                                Label("Guardar en Keychain y activar", systemImage: "checkmark.shield.fill")
                                    .font(ImprovingFont.caption(11.5))
                                    .fontWeight(.bold)
                                    .foregroundColor(.white)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 8)
                                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(BevelColors.emeraldEnd))
                            }
                            .buttonStyle(.plain)

                            Text("1) Obtén tu Auth Key de 32 hex (sin desvincular la pulsera en Zepp). 2) Guárdala aquí (solo se almacena cifrada en el Keychain de este iPhone). 3) En Ajustes de iOS → Zepp → Bluetooth, desactívalo para que Zepp no compita por el canal cifrado.")
                                .font(ImprovingFont.caption(10))
                                .foregroundColor(BevelColors.textMuted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.top, 2)
                    }

                    if let fb = authKeyFeedback, !fb.isEmpty {
                        Text(fb)
                            .font(ImprovingFont.caption(10.5))
                            .foregroundColor(authKeyFeedbackError ? BevelColors.coralHigh : BevelColors.emeraldEnd)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(BevelColors.cardSubtle.opacity(0.75)))

                // Direct Firmware Sensor Settings & Native Readiness/PAI Telemetry (0x000A / 0x0049 / 0x0022)
                if telemetry.isChannelAuthenticated {
                    let ns = telemetry.nativeHealthSettings
                    let hasAnySetting = ns.hrPushEnabled != nil || ns.hrContinuous != nil || ns.stressEnabled != nil || ns.smartSpo2Enabled != nil || ns.supportsRestart
                    if hasAnySetting || telemetry.latestStrapReadiness != nil || telemetry.latestPaiRecord != nil {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 6) {
                                Image(systemName: "slider.horizontal.3")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundColor(BevelColors.emeraldEnd)
                                Text("CONTROL DIRECTO DEL HARDWARE (0x000A)")
                                    .font(ImprovingFont.microLabel(9.5))
                                    .foregroundColor(BevelColors.textMuted)
                                Spacer()
                                if let worn = ns.wearStatus {
                                    Text(worn ? "En muñeca" : "Sin llevar")
                                        .font(ImprovingFont.microLabel(9))
                                        .foregroundColor(worn ? BevelColors.emeraldEnd : BevelColors.amberStart)
                                }
                            }

                            if telemetry.latestStrapReadiness?.score != nil || telemetry.latestPaiRecord != nil {
                                HStack(spacing: 8) {
                                    if let rScore = telemetry.latestStrapReadiness?.score {
                                        helioStatPill(
                                            title: "READINESS HELIO",
                                            value: "\(rScore)/100",
                                            icon: "bolt.shield.fill",
                                            tint: BevelColors.emeraldEnd
                                        )
                                    }
                                    if let pai = telemetry.latestPaiRecord {
                                        helioStatPill(
                                            title: "PAI 7D",
                                            value: String(format: "%.0f", pai.totalPai),
                                            icon: "flame.fill",
                                            tint: BevelColors.amberStart
                                        )
                                    }
                                }
                            }

                            if let hrPush = ns.hrPushEnabled {
                                Toggle(isOn: Binding(
                                    get: { hrPush },
                                    set: { store.setHelioNativeHealthBoolSetting(key: HelioSettingsCodec.keyHrPush, enabled: $0) }
                                )) {
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text("Empuje de FC BLE (0x180D)")
                                            .font(ImprovingFont.caption(12))
                                            .fontWeight(.semibold)
                                            .foregroundColor(BevelColors.textPrimary)
                                        Text("Activa o desactiva la emisión de FC sin abrir Zepp.")
                                            .font(ImprovingFont.caption(10))
                                            .foregroundColor(BevelColors.textMuted)
                                    }
                                }
                                .tint(BevelColors.emeraldEnd)
                            }

                            if let hrCont = ns.hrContinuous {
                                Toggle(isOn: Binding(
                                    get: { hrCont },
                                    set: { store.setHelioNativeContinuousHr($0) }
                                )) {
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text("Medición FC continua 24h")
                                            .font(ImprovingFont.caption(12))
                                            .fontWeight(.semibold)
                                            .foregroundColor(BevelColors.textPrimary)
                                        Text("Mantiene muestreo continuo + detección de actividad.")
                                            .font(ImprovingFont.caption(10))
                                            .foregroundColor(BevelColors.textMuted)
                                    }
                                }
                                .tint(BevelColors.emeraldEnd)
                            }

                            if let stressOn = ns.stressEnabled {
                                Toggle(isOn: Binding(
                                    get: { stressOn },
                                    set: { store.setHelioNativeHealthBoolSetting(key: HelioSettingsCodec.keyStress, enabled: $0) }
                                )) {
                                    Text("Monitorización de estrés 24h")
                                        .font(ImprovingFont.caption(12))
                                        .fontWeight(.semibold)
                                        .foregroundColor(BevelColors.textPrimary)
                                }
                                .tint(BevelColors.emeraldEnd)
                            }

                            if let spo2On = ns.smartSpo2Enabled {
                                Toggle(isOn: Binding(
                                    get: { spo2On },
                                    set: { store.setHelioNativeHealthBoolSetting(key: HelioSettingsCodec.keySmartSpo2, enabled: $0) }
                                )) {
                                    Text("SpO₂ automático nocturno")
                                        .font(ImprovingFont.caption(12))
                                        .fontWeight(.semibold)
                                        .foregroundColor(BevelColors.textPrimary)
                                }
                                .tint(BevelColors.emeraldEnd)
                            }

                            if ns.supportsRestart {
                                Button {
                                    AppHaptics.lightImpact()
                                    showRebootConfirm = true
                                } label: {
                                    Label("Reiniciar Amazfit Helio Strap", systemImage: "arrow.clockwise.circle")
                                        .font(ImprovingFont.caption(11.5))
                                        .fontWeight(.semibold)
                                        .foregroundColor(BevelColors.amberStart)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 7.5)
                                        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(BevelColors.amberSoftBg))
                                }
                                .buttonStyle(.plain)
                                .padding(.top, 2)
                            }
                        }
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(BevelColors.cardSubtle.opacity(0.75)))
                    }
                }

                // Apple Health Deduplicated Export + Official Zepp Historical ZIP/CSV Importer
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        Image(systemName: "heart.text.square.fill")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(BevelColors.coralHigh)
                        Text("APPLE SALUD Y MIGRACIÓN ZEPP")
                            .font(ImprovingFont.microLabel(9.5))
                            .foregroundColor(BevelColors.textMuted)
                        Spacer()
                        if let lastHk = telemetry.lastHealthKitExportDate {
                            Text(AppFormatters.hhmmString(from: lastHk))
                                .font(ImprovingFont.caption(10))
                                .monospacedDigit()
                                .foregroundColor(BevelColors.textMuted)
                        }
                    }

                    Toggle(isOn: Binding(
                        get: { telemetry.autoExportHealthKitEnabled },
                        set: { store.setHelioAutoExportHealthKitEnabled($0) }
                    )) {
                        VStack(alignment: .leading, spacing: 1.5) {
                            Text("Exportar Helio a Apple Salud (sin duplicados)")
                                .font(ImprovingFont.caption(12))
                                .fontWeight(.semibold)
                                .foregroundColor(BevelColors.textPrimary)
                            Text("Escribe sueño, VFC densa, FC, FCR, SpO₂, respiración y entrenos en Apple Salud comprobando antes que no existan de Apple Watch o Zepp.")
                                .font(ImprovingFont.caption(10))
                                .foregroundColor(BevelColors.textMuted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .tint(BevelColors.emeraldEnd)

                    HStack(spacing: 8) {
                        Button {
                            AppHaptics.lightImpact()
                            store.exportHelioDataToAppleHealthNow(daysBack: 14)
                        } label: {
                            HStack(spacing: 5) {
                                if telemetry.isExportingHealthKit {
                                    ProgressView().scaleEffect(0.7)
                                } else {
                                    Image(systemName: "square.and.arrow.up.fill")
                                        .font(.system(size: 11, weight: .bold))
                                }
                                Text(telemetry.isExportingHealthKit ? "Exportando…" : "Exportar ahora")
                                    .font(ImprovingFont.caption(11))
                                    .fontWeight(.semibold)
                            }
                            .foregroundColor(BevelColors.coralHigh)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7.5)
                            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(BevelColors.coralHigh.opacity(0.12)))
                        }
                        .buttonStyle(.plain)
                        .disabled(telemetry.isExportingHealthKit)

                        Button {
                            AppHaptics.lightImpact()
                            showZeppImporter = true
                        } label: {
                            Label("Importar Zepp ZIP/CSV", systemImage: "tray.and.arrow.down.fill")
                                .font(ImprovingFont.caption(11))
                                .fontWeight(.semibold)
                                .foregroundColor(BevelColors.skyBlue)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 7.5)
                                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(BevelColors.skyBlue.opacity(0.14)))
                        }
                        .buttonStyle(.plain)
                    }

                    if let hkStatus = telemetry.healthKitExportStatus, !hkStatus.isEmpty {
                        Text(hkStatus)
                            .font(ImprovingFont.caption(10))
                            .foregroundColor(BevelColors.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if store.importStatus.isImporting {
                        HStack(spacing: 6) {
                            ProgressView().scaleEffect(0.7)
                            Text(store.importStatus.summaryMessage ?? "Importando histórico…")
                                .font(ImprovingFont.caption(10))
                                .foregroundColor(BevelColors.skyBlue)
                        }
                    } else if let err = store.importStatus.errorMessage, !err.isEmpty {
                        Text(err)
                            .font(ImprovingFont.caption(10))
                            .foregroundColor(BevelColors.coralHigh)
                            .fixedSize(horizontal: false, vertical: true)
                    } else if let msg = store.importStatus.summaryMessage, !msg.isEmpty {
                        Text(msg)
                            .font(ImprovingFont.caption(10))
                            .foregroundColor(BevelColors.emeraldEnd)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(BevelColors.cardSubtle.opacity(0.75)))

                // Biofeedback Lab + Circadian DLMO + 48h Diagnostics (100% real BLE 0x180D HR/R-R + ANCS!)
                VStack(alignment: .leading, spacing: 8) {
                    Text("LABORATORIO EN DIRECTO · HELIO BLE")
                        .font(ImprovingFont.microLabel(9.5))
                        .foregroundColor(BevelColors.textMuted)

                    HStack(spacing: 7) {
                        Button {
                            AppHaptics.lightImpact()
                            showVagalSheet = true
                        } label: {
                            VStack(spacing: 4) {
                                Image(systemName: "wind")
                                    .font(.system(size: 13.5, weight: .bold))
                                    .foregroundColor(BevelColors.skyBlue)
                                Text("Vagal R-R")
                                    .font(ImprovingFont.caption(10.5))
                                    .fontWeight(.semibold)
                                    .foregroundColor(BevelColors.textPrimary)
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(BevelColors.cardSubtle))
                        }
                        .buttonStyle(.plain)

                        Button {
                            AppHaptics.lightImpact()
                            showCardioCoachSheet = true
                        } label: {
                            VStack(spacing: 4) {
                                Image(systemName: "figure.run")
                                    .font(.system(size: 13.5, weight: .bold))
                                    .foregroundColor(BevelColors.emeraldEnd)
                                Text("Coach Zonas")
                                    .font(ImprovingFont.caption(10.5))
                                    .fontWeight(.semibold)
                                    .foregroundColor(BevelColors.textPrimary)
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(BevelColors.cardSubtle))
                        }
                        .buttonStyle(.plain)

                        Button {
                            AppHaptics.lightImpact()
                            showOrthostaticSheet = true
                        } label: {
                            VStack(spacing: 4) {
                                Image(systemName: "figure.stand")
                                    .font(.system(size: 13.5, weight: .bold))
                                    .foregroundColor(BevelColors.periwinkleStart)
                                Text("Ortostático")
                                    .font(ImprovingFont.caption(10.5))
                                    .fontWeight(.semibold)
                                    .foregroundColor(BevelColors.textPrimary)
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(BevelColors.cardSubtle))
                        }
                        .buttonStyle(.plain)

                        Button {
                            AppHaptics.lightImpact()
                            store.openHelioLiveWorkout()
                        } label: {
                            VStack(spacing: 4) {
                                Image(systemName: store.helioLiveWorkout.isActive ? "waveform.circle.fill" : "record.circle.fill")
                                    .font(.system(size: 13.5, weight: .bold))
                                    .foregroundColor(store.helioLiveWorkout.isActive ? BevelColors.emeraldEnd : BevelColors.coralHigh)
                                Text(store.helioLiveWorkout.isActive ? "En curso" : "Entreno")
                                    .font(ImprovingFont.caption(10.5))
                                    .fontWeight(.semibold)
                                    .foregroundColor(BevelColors.textPrimary)
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(BevelColors.cardSubtle))
                        }
                        .buttonStyle(.plain)
                    }

                    Toggle(isOn: Binding(
                        get: { store.whoopCircadianDlmoHapticEnabled },
                        set: { store.setWhoopCircadianDlmoHaptic($0) }
                    )) {
                        VStack(alignment: .leading, spacing: 1.5) {
                            Text("Aviso circadiano DLMO antes de dormir")
                                .font(ImprovingFont.caption(12))
                                .fontWeight(.semibold)
                                .foregroundColor(BevelColors.textPrimary)
                            Text("Envía un aviso suave por ANCS/BLE al acercarse tu ventana natural de melatonina.")
                                .font(ImprovingFont.caption(10))
                                .foregroundColor(BevelColors.textMuted)
                        }
                    }
                    .tint(BevelColors.emeraldEnd)
                    .padding(.top, 2)

                    let bleRrCaption: String = {
                        if telemetry.isChannelAuthenticated {
                            return "Canal cifrado 0xFEE0 · VFC completa ✓"
                        }
                        if telemetry.rrPacketsReceived > 0 {
                            return "R-R BLE activo · \(telemetry.rrPacketsReceived) pkt"
                        }
                        if telemetry.packetsReceived >= 15 {
                            return "BLE solo FC · VFC vía Salud (Zepp)"
                        }
                        return "VFC RMSSD aislado · BLE \(telemetry.packetsReceived > 0 ? "\(telemetry.packetsReceived) pkt" : "listo")"
                    }()
                    HStack(spacing: 8) {
                        Label(bleRrCaption, systemImage: "waveform.path.ecg")
                            .font(ImprovingFont.caption(10.5))
                            .foregroundColor(BevelColors.textSecondary)
                            .lineLimit(1)
                        Spacer()
                        Button {
                            let diagJson = store.exportDualSensorDiagnosticsJson()
                            UIPasteboard.general.setItems(
                                [[UTType.plainText.identifier: diagJson]],
                                options: [
                                    .localOnly: true,
                                    .expirationDate: Date().addingTimeInterval(120)
                                ]
                            )
                            AppHaptics.lightImpact()
                            diagnosticCopied = true
                        } label: {
                            Label(diagnosticCopied ? "Copiado 48h" : "Diagnóstico 48h", systemImage: diagnosticCopied ? "checkmark.circle.fill" : "doc.on.doc")
                                .font(ImprovingFont.caption(10.5))
                                .fontWeight(.semibold)
                                .foregroundColor(diagnosticCopied ? BevelColors.emeraldEnd : BevelColors.skyBlue)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(BevelColors.cardSubtle.opacity(0.65)))

                // Collapsible 4-step Setup Guide + BLE Logs
                HStack(spacing: 12) {
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) { showSetupGuide.toggle() }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "questionmark.circle")
                            Text(showSetupGuide ? "Ocultar guía" : "Cómo configurar Zepp + Helio")
                        }
                        .font(ImprovingFont.caption(11))
                        .foregroundColor(BevelColors.skyBlue)
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) { showBleLogs.toggle() }
                    } label: {
                        Text(showBleLogs ? "Ocultar registro" : "Registro BLE")
                            .font(ImprovingFont.caption(11))
                            .foregroundColor(BevelColors.textMuted)
                    }
                    .buttonStyle(.plain)
                }

                if showSetupGuide {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("1. Modo Directo Completo (recomendado): pulsa «Conectar cuenta Zepp (1 paso)» arriba para guardar tu Auth Key cifrada en el Keychain, desactiva Bluetooth en Ajustes de iOS → Zepp y conecta tu Helio Strap aquí. Así descargas toda la curva nocturna de VFC RMSSD, fases de sueño, estrés nativo, SpO₂, respiración y temperatura sin usar Zepp.")
                        Text("2. Empuje de FC en directo (0x180D): antes de pausar el Bluetooth de Zepp, asegúrate de tener activo Zepp → Amazfit Helio Strap → Monitorización de salud → «Empuje de frecuencia cardíaca» para ver tu pulso latido a latido en Hoy, Entrenos en vivo, Coach Zonas y Alarma inteligente.")
                        Text("3. Alarma inteligente por sueño ligero: activa Improving en Zepp → Notificaciones → Alertas de apps para vibración en muñeca; Improving además programa automáticamente el respaldo local en tu iPhone a la hora límite respetando tus días activos.")
                        Text("4. Ecosistema Apple Salud e histórico Zepp: activa «Exportar Helio a Apple Salud» para compartir tus métricas sin duplicados con otras apps, e importa tu archivo GDPR ZIP/CSV de Zepp para traer meses o años de histórico.")
                    }
                    .font(ImprovingFont.caption(11))
                    .foregroundColor(BevelColors.textSecondary)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(BevelColors.cardSubtle))
                }

                if showBleLogs {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(Array(telemetry.bleLogs.prefix(8).enumerated()), id: \.offset) { _, line in
                            Text(line)
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundColor(BevelColors.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(BevelColors.cardSubtle))
                }
            }
            .padding(14)
        }
        .sheet(isPresented: $showVagalSheet) {
            VagalResonanceBiofeedbackSheet(store: store, bio: store.liveBiofeedback, telemetry: store.liveBleTelemetry)
        }
        .sheet(isPresented: $showCardioCoachSheet) {
            CardioZoneHapticCoachSheet(store: store, bio: store.liveBiofeedback, telemetry: store.liveBleTelemetry)
        }
        .sheet(isPresented: $showOrthostaticSheet) {
            OrthostaticTestSheet(store: store, bio: store.liveBiofeedback, telemetry: store.liveBleTelemetry)
        }
        .sheet(isPresented: $showZeppLoginSheet) {
            HelioZeppLoginSheet { hexKey, deviceLabel in
                let res = store.saveHelioAuthKey(hexKey)
                authKeyFeedback = res.ok ? "\(deviceLabel): \(res.message)" : res.message
                authKeyFeedbackError = !res.ok
                if res.ok && telemetry.connectionState != .connected {
                    if store.helioHasSavedStrap {
                        store.reconnectHelioStrap()
                    } else {
                        store.scanForHelioStrap()
                    }
                }
            }
        }
        .fileImporter(
            isPresented: $showZeppImporter,
            allowedContentTypes: [.zip, .commaSeparatedText, .plainText, .data],
            allowsMultipleSelection: true
        ) { result in
            if case .success(let urls) = result {
                store.importExportFiles(urls: urls)
            }
        }
        .confirmationDialog(
            "¿Reiniciar tu Amazfit Helio Strap?",
            isPresented: $showRebootConfirm,
            titleVisibility: .visible
        ) {
            Button("Reiniciar pulsera", role: .destructive) {
                store.rebootHelioStrap()
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("No se borrarán tus datos almacenados. La conexión Bluetooth se restablecerá en unos segundos.")
        }
    }

    private func helioStatPill(title: String, value: String, icon: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundColor(tint)
                Text(title)
                    .font(ImprovingFont.microLabel(8.5))
                    .foregroundColor(BevelColors.textMuted)
                    .lineLimit(1)
            }
            Text(value)
                .font(ImprovingFont.caption(12.5))
                .fontWeight(.bold)
                .monospacedDigit()
                .foregroundColor(BevelColors.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(BevelColors.cardSubtle))
    }
}