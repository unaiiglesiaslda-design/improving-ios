import SwiftUI
import UIKit
import UniformTypeIdentifiers
import AppleWatchReader
import WhoopBLE

// MARK: - 1. Sensores y Dispositivos Sub-Hub (Clean 4-Row Directory — Zero Stacked Walls)

struct SettingsSensorsHubScreen: View {
    var store: ImprovingStore
    let onBack: () -> Void
    let onNavigate: (OverlayRoute) -> Void

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                DetailSheetHeader(title: "Sensores y fuentes", onBack: onBack)

                // Live WHOOP Offload Progress Banner (only when actively syncing history!)
                if AppDistributionChannel.supportsProprietaryWearableProtocols && store.liveBleTelemetry.isOffloadingHistory {
                    WhoopOffloadProgressCard(telemetry: store.liveBleTelemetry, compact: true) {
                        onNavigate(.settingsWhoop)
                    }
                    .padding(.horizontal, 16)
                }

                // Live Amazfit Helio Strap Direct History Sync Banner (only when actively syncing 0xFEE0!)
                if AppDistributionChannel.supportsProprietaryWearableProtocols && store.helioTelemetry.isSyncingDirectHistory {
                    Button {
                        onNavigate(.settingsHelio)
                    } label: {
                        HStack(spacing: 10) {
                            ProgressView()
                                .scaleEffect(0.8)
                                .tint(BevelColors.skyBlue)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Sincronizando Amazfit Helio Strap (0xFEE0)")
                                    .font(ImprovingFont.caption(12))
                                    .fontWeight(.bold)
                                    .foregroundColor(BevelColors.textPrimary)
                                Text(store.helioTelemetry.directSyncStatusText ?? "Descargando sueño, VFC nocturna y actividad…")
                                    .font(ImprovingFont.caption(10.5))
                                    .foregroundColor(BevelColors.textSecondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(BevelColors.textMuted)
                        }
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(BevelColors.card))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(BevelColors.skyBlue.opacity(0.35), lineWidth: 0.8))
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 16)
                }

                // Wearables Bluetooth Directos
                SettingsSectionGroupCard(title: AppDistributionChannel.supportsProprietaryWearableProtocols ? "WEARABLES BLUETOOTH (BLE)" : "SENSORES BLUETOOTH ESTÁNDAR") {
                    if AppDistributionChannel.supportsProprietaryWearableProtocols {
                        SettingsMenuRowView(
                            icon: "dot.radiowaves.left.and.right",
                            iconColor: BevelColors.emeraldEnd,
                            title: store.whoopDeviceName.isEmpty ? "WHOOP BLE" : store.whoopDeviceName,
                            subtitle: whoopSubtitle,
                            badge: store.whoopConnected ? (store.whoopBatteryPct.map { "\($0)%" } ?? "Activa") : (store.whoopHasSavedStrap ? "Guardada" : nil),
                            badgeColor: store.whoopConnected ? BevelColors.emeraldEnd : BevelColors.textSecondary
                        ) {
                            onNavigate(.settingsWhoop)
                        }

                        Divider().background(BevelColors.divider).padding(.leading, 52)

                        SettingsMenuRowView(
                            icon: "bolt.heart.fill",
                            iconColor: BevelColors.skyBlue,
                            title: "Amazfit Helio Strap",
                            subtitle: helioSubtitle,
                            badge: store.helioConnected
                                ? (store.helioTelemetry.hrServiceMissing ? "Sin FC" : (store.helioBatteryPct.map { "\($0)%" } ?? "BLE ✓"))
                                : (store.latestHelioHealthKitSyncDate != nil ? "Salud ✓" : (store.helioHasSavedStrap ? "Guardada" : nil)),
                            badgeColor: store.helioTelemetry.hrServiceMissing ? BevelColors.amberStart : BevelColors.skyBlue
                        ) {
                            onNavigate(.settingsHelio)
                        }
                    } else {
                        SettingsMenuRowView(
                            icon: "bolt.heart.fill",
                            iconColor: BevelColors.skyBlue,
                            title: "Monitor cardíaco Bluetooth (BLE)",
                            subtitle: store.helioConnected
                                ? (store.helioTelemetry.liveHrBpm.map { "Conectado · ♥ \($0) ppm en directo" } ?? "Sensor Bluetooth estándar (0x180D) conectado")
                                : "Bandas de pecho, brazaletes y monitores FC Bluetooth estándar",
                            badge: store.helioConnected ? (store.helioBatteryPct.map { "\($0)%" } ?? "BLE ✓") : (store.helioHasSavedStrap ? "Guardado" : nil),
                            badgeColor: store.helioConnected ? BevelColors.emeraldEnd : BevelColors.skyBlue
                        ) {
                            onNavigate(.settingsHelio)
                        }
                    }
                }

                // Apple Health & Automations
                SettingsSectionGroupCard(title: "APPLE WATCH, SALUD Y AUTOMATIZACIÓN") {
                    SettingsMenuRowView(
                        icon: "heart.text.square.fill",
                        iconColor: BevelColors.redAlert,
                        title: "Apple Health (HealthKit)",
                        subtitle: store.healthKitAuthorized ? "Conectado · \(store.healthKitLastSyncText)" : "Conectar permisos en vivo (sueño, VFC, GPS)",
                        badge: appleWatchBadgeText,
                        badgeColor: appleWatchBadgeColor
                    ) {
                        onNavigate(.settingsAppleHealth)
                    }

                    Divider().background(BevelColors.divider).padding(.leading, 52)

                    SettingsMenuRowView(
                        icon: "bolt.badge.automatic.fill",
                        iconColor: BevelColors.indigoEnd,
                        title: "Atajos e importación automática",
                        subtitle: store.autoSyncStatusText,
                        badge: store.autoRunShortcutOnOpen ? "Auto" : nil,
                        badgeColor: BevelColors.indigoEnd
                    ) {
                        onNavigate(.settingsShortcuts)
                    }
                }

                // Quick Jump to Physiology Calibration
                SettingsSectionGroupCard(title: "CALIBRACIÓN") {
                    SettingsMenuRowView(
                        icon: "waveform.path.ecg",
                        iconColor: BevelColors.greenPrimary,
                        title: "Motor fisiológico y protocolo VFC",
                        subtitle: AppDistributionChannel.supportsProprietaryWearableProtocols
                            ? "\(AppDistributionChannel.displayName(for: store.hrvCalculationMethod)) (\(store.hrvCalculationMethod.pickerSubtitle)) · \(store.dualSensorFusionMode.displayName)"
                            : "\(AppDistributionChannel.displayName(for: store.hrvCalculationMethod)) (\(store.hrvCalculationMethod.pickerSubtitle))",
                        badge: AppDistributionChannel.shortLabel(for: store.hrvCalculationMethod),
                        badgeColor: BevelColors.greenPrimary
                    ) {
                        onNavigate(.settingsPhysiology)
                    }
                }
            }
            .padding(.bottom, 120)
        }
        .background(BevelColors.canvas)
    }

    private var whoopSubtitle: String {
        if store.whoopConnected {
            if let hr = store.liveBleTelemetry.liveHrBpm {
                return "Conectada · ♥ \(hr) ppm · Fusión \(store.dualSensorFusionMode.displayName)"
            }
            return "Conectada · Fusión \(store.dualSensorFusionMode.displayName)"
        }
        return "Conexión directa sin suscripción, 437 Hz PPG, hápticos y offload"
    }

    private var helioSubtitle: String {
        if store.helioTelemetry.isSyncingDirectHistory {
            return store.helioTelemetry.directSyncStatusText ?? "Descargando historial directo (0xFEE0)…"
        }
        let modePrefix = store.helioTelemetry.isChannelAuthenticated ? "Modo Directo 0xFEE0" : "BLE activo"
        if store.helioConnected, let hr = store.helioTelemetry.liveHrBpm {
            return "\(modePrefix) · ♥ \(hr) ppm en directo"
        }
        if store.helioConnected {
            return store.helioTelemetry.directBatteryCharging == true
                ? "\(modePrefix) · ⚡ Cargando"
                : "\(modePrefix) · Conectada por Bluetooth"
        }
        return store.helioTelemetry.hasAuthKey
            ? "Auth Key lista (0xFEE0) · Toca para conectar y descargar"
            : "Frecuencia cardíaca BLE en directo + Modo Directo 0xFEE0 + Apple Salud"
    }

    private var appleWatchBadgeText: String? {
        guard store.healthKitAuthorized else { return nil }
        switch store.currentSensorWearSnapshot.watchStatus {
        case .worn: return "Watch ✓"
        case .offWrist: return "Watch off"
        case .unknown: return "Activo"
        }
    }

    private var appleWatchBadgeColor: Color {
        guard store.healthKitAuthorized else { return BevelColors.amberStart }
        switch store.currentSensorWearSnapshot.watchStatus {
        case .worn: return BevelColors.emeraldEnd
        case .offWrist: return BevelColors.amberStart
        case .unknown: return BevelColors.skyBlue
        }
    }
}

// MARK: - 2. WHOOP BLE Dedicated Screen

struct SettingsWhoopScreen: View {
    var store: ImprovingStore
    let onBack: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                DetailSheetHeader(title: "WHOOP BLE", onBack: onBack)
                WhoopDualSensorHubCard(store: store)
                    .padding(.horizontal, 16)
            }
            .padding(.bottom, 120)
        }
        .background(BevelColors.canvas)
    }
}

// MARK: - 3. Amazfit Helio Strap / Standard Bluetooth HR Sensor Dedicated Screen

struct SettingsHelioScreen: View {
    var store: ImprovingStore
    let onBack: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                DetailSheetHeader(
                    title: AppDistributionChannel.supportsProprietaryWearableProtocols ? "Amazfit Helio Strap" : "Monitor cardíaco BLE",
                    onBack: onBack
                )
                if AppDistributionChannel.supportsProprietaryWearableProtocols {
                    HelioStrapHubCard(store: store, telemetry: store.helioTelemetry)
                        .padding(.horizontal, 16)
                } else {
                    StandardBleHeartRateCard(store: store, telemetry: store.helioTelemetry)
                        .padding(.horizontal, 16)
                }
            }
            .padding(.bottom, 120)
        }
        .background(BevelColors.canvas)
    }
}

private struct StandardBleHeartRateCard: View {
    var store: ImprovingStore
    var telemetry: HelioLiveTelemetryState

    var body: some View {
        let isScanning = (telemetry.connectionState == .scanning)
        BevelCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    Image(systemName: "bolt.heart.fill")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundColor(BevelColors.skyBlue)
                        .frame(width: 44, height: 44)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(BevelColors.skySoftBg))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.helioConnected ? telemetry.deviceName : "Monitor de FC Bluetooth (0x180D)")
                            .font(ImprovingFont.cardTitle(15.5))
                            .foregroundColor(BevelColors.textPrimary)
                        Text(store.helioConnected
                             ? (telemetry.liveHrBpm.map { "Conectado · ♥ \($0) ppm en tiempo real" } ?? "Conectado por Bluetooth estándar")
                             : "Compatible con bandas pectorales, brazaletes ópticos y sensores cardíacos Bluetooth estándar.")
                            .font(ImprovingFont.caption(11.5))
                            .foregroundColor(BevelColors.textSecondary)
                    }
                }

                if store.helioConnected {
                    HStack(spacing: 10) {
                        if let bpm = telemetry.liveHrBpm {
                            Label("\(bpm) ppm", systemImage: "heart.fill")
                                .font(ImprovingFont.caption(12))
                                .fontWeight(.bold)
                                .foregroundColor(BevelColors.coralHigh)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Capsule().fill(BevelColors.coralSoftBg))
                        }
                        if let batt = store.helioBatteryPct {
                            Label("\(batt)%", systemImage: "battery.75")
                                .font(ImprovingFont.caption(12))
                                .fontWeight(.bold)
                                .foregroundColor(BevelColors.emeraldEnd)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Capsule().fill(BevelColors.greenSoftBg))
                        }
                    }

                    Button {
                        AppHaptics.lightImpact()
                        store.disconnectHelioStrap()
                    } label: {
                        Text("Desconectar sensor")
                            .font(ImprovingFont.caption(13))
                            .fontWeight(.bold)
                            .foregroundColor(BevelColors.coralHigh)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(RoundedRectangle(cornerRadius: 12).fill(BevelColors.coralSoftBg))
                    }
                    .buttonStyle(.plain)
                } else {
                    Button {
                        AppHaptics.mediumImpact()
                        if isScanning {
                            store.stopHelioScan()
                        } else {
                            store.scanForHelioStrap()
                        }
                    } label: {
                        HStack(spacing: 7) {
                            Image(systemName: isScanning ? "stop.circle.fill" : "dot.radiowaves.left.and.right")
                            Text(isScanning ? "Detener búsqueda…" : "Buscar sensores cardíacos BLE")
                        }
                        .font(ImprovingFont.caption(13))
                        .fontWeight(.bold)
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(RoundedRectangle(cornerRadius: 12).fill(isScanning ? BevelColors.amberStart : BevelColors.skyBlue))
                    }
                    .buttonStyle(.plain)

                    if !telemetry.discoveredDevices.isEmpty {
                        VStack(spacing: 8) {
                            ForEach(telemetry.discoveredDevices) { dev in
                                Button {
                                    AppHaptics.selection()
                                    store.connectHelioStrap(id: dev.id)
                                } label: {
                                    HStack {
                                        Text(dev.name)
                                            .font(ImprovingFont.caption(13))
                                            .fontWeight(.semibold)
                                            .foregroundColor(BevelColors.textPrimary)
                                        Spacer()
                                        Text("Conectar")
                                            .font(ImprovingFont.caption(12))
                                            .fontWeight(.bold)
                                            .foregroundColor(BevelColors.skyBlue)
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 9)
                                    .background(RoundedRectangle(cornerRadius: 10).fill(BevelColors.cardSubtle))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                Text("Usa el perfil abierto Bluetooth SIG Heart Rate Service (0x180D) y Battery Service (0x180F) para registrar tu frecuencia cardíaca e intervalos R-R en entrenamientos y biofeedback.")
                    .font(ImprovingFont.caption(11))
                    .foregroundColor(BevelColors.textMuted)
            }
            .padding(16)
        }
    }
}

// MARK: - 4. Apple Health (HealthKit) Dedicated Screen

struct SettingsAppleHealthScreen: View {
    var store: ImprovingStore
    let onBack: () -> Void
    let onNavigate: (OverlayRoute) -> Void

    @State private var showHealthExportImporter: Bool = false

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                DetailSheetHeader(title: "Apple Health", onBack: onBack)

                BevelCard {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Image(systemName: "heart.text.square.fill")
                                .font(.system(size: 24))
                                .foregroundColor(BevelColors.redAlert)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Apple Health (HealthKit en vivo)")
                                    .font(ImprovingFont.cardTitle(15.5))
                                    .foregroundColor(BevelColors.textPrimary)
                                Text("Sueño, VFC latido a latido, entrenamientos, rutas GPS y constantes")
                                    .font(ImprovingFont.caption(11.5))
                                    .foregroundColor(BevelColors.textSecondary)
                            }
                            Spacer()
                        }

                        HStack(spacing: 10) {
                            Button {
                                store.connectAndSyncAppleHealth(days: 60)
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "arrow.triangle.2.circlepath")
                                    Text(store.healthKitSyncing ? "Sincronizando…" : (store.healthKitAuthorized ? "Re-sincronizar 60 d" : "Conectar Salud en vivo"))
                                }
                                .font(ImprovingFont.caption(12.5))
                                .fontWeight(.semibold)
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 11)
                                .background(RoundedRectangle(cornerRadius: 12).fill(BevelColors.emeraldEnd))
                            }
                            .disabled(store.healthKitSyncing)

                            if store.healthKitAuthorized {
                                Button {
                                    Task {
                                        await store.syncRecentAppleHealth(days: 3, showBanner: true)
                                    }
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: "bolt.fill")
                                        Text("Sync rápida")
                                    }
                                    .font(ImprovingFont.caption(12.5))
                                    .fontWeight(.semibold)
                                    .foregroundColor(.white)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 11)
                                    .background(RoundedRectangle(cornerRadius: 12).fill(BevelColors.indigoEnd))
                                }
                                .disabled(store.healthKitSyncing)
                            } else {
                                Button {
                                    showHealthExportImporter = true
                                } label: {
                                    HStack(spacing: 6) {
                                        Image(systemName: "square.and.arrow.down")
                                        Text(store.importStatus.isImporting ? "Leyendo…" : "Importar .zip / .xml")
                                    }
                                    .font(ImprovingFont.caption(12.5))
                                    .fontWeight(.semibold)
                                    .foregroundColor(.white)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 11)
                                    .background(RoundedRectangle(cornerRadius: 12).fill(BevelColors.floatingDarkButton))
                                }
                            }
                        }

                        if store.healthKitAuthorized {
                            Button {
                                showHealthExportImporter = true
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "square.and.arrow.down")
                                    Text(store.importStatus.isImporting ? "Leyendo archivo…" : "Importar historial exportar.zip / export.xml")
                                }
                                .font(ImprovingFont.caption(12))
                                .fontWeight(.semibold)
                                .foregroundColor(BevelColors.textSecondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                                .background(RoundedRectangle(cornerRadius: 10).fill(BevelColors.cardSubtle))
                            }
                            .buttonStyle(.plain)
                        }

                        Divider().background(BevelColors.divider)

                        HStack(alignment: .top, spacing: 6) {
                            Image(systemName: store.healthKitAuthorized ? "checkmark.circle.fill" : "info.circle.fill")
                                .font(.system(size: 12))
                                .foregroundColor(store.healthKitAuthorized ? BevelColors.emeraldEnd : BevelColors.amberStart)
                                .padding(.top, 1)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Estado HealthKit: \(store.healthKitLastSyncText)")
                                    .font(ImprovingFont.caption(11.5))
                                    .foregroundColor(store.healthKitAuthorized ? BevelColors.emeraldEnd : BevelColors.textPrimary)
                                if !store.healthKitAuthorized {
                                    Text("Pulsa «Conectar Salud en vivo» para otorgar permisos a Apple Salud (incluye rutas GPS, serie latido a latido y entrenamientos).")
                                        .font(ImprovingFont.caption(10.5))
                                        .foregroundColor(BevelColors.textMuted)
                                }
                            }
                        }

                        if let okMsg = store.importStatus.summaryMessage, store.importStatus.errorMessage == nil {
                            HStack(spacing: 6) {
                                Image(systemName: "checkmark.circle.fill").foregroundColor(BevelColors.emeraldEnd)
                                Text(okMsg).font(ImprovingFont.caption(12)).fontWeight(.semibold).foregroundColor(BevelColors.emeraldEnd)
                            }
                        }
                        if let errMsg = store.importStatus.errorMessage {
                            Text(errMsg).font(ImprovingFont.caption(12)).foregroundColor(BevelColors.redAlert)
                        }
                        if !store.realHistory.isEmpty {
                            Text("\(store.realHistory.count) días reales almacenados en este iPhone (cero datos inventados).")
                                .font(ImprovingFont.caption(11.5))
                                .foregroundColor(BevelColors.textPrimary)
                        }
                    }
                    .padding(16)
                }
                .padding(.horizontal, 16)

                // Link to Dedicated Physiology Motor & HRV Method
                SettingsSectionGroupCard(title: "CALIBRACIÓN DE VFC") {
                    SettingsMenuRowView(
                        icon: "waveform.path.ecg",
                        iconColor: BevelColors.greenPrimary,
                        title: "Protocolo VFC y diagnóstico de hoy",
                        subtitle: "Protocolo \(AppDistributionChannel.displayName(for: store.hrvCalculationMethod)) (\(store.hrvCalculationMethod.pickerSubtitle)) · \(store.hrvCalculationMethod.baselineWindowDays) d de base",
                        badge: AppDistributionChannel.shortLabel(for: store.hrvCalculationMethod),
                        badgeColor: BevelColors.greenPrimary
                    ) {
                        onNavigate(.settingsPhysiology)
                    }
                }
            }
            .padding(.bottom, 120)
        }
        .background(BevelColors.canvas)
        .fileImporter(
            isPresented: $showHealthExportImporter,
            allowedContentTypes: [.zip, .xml, .json, .plainText, .commaSeparatedText, .data],
            allowsMultipleSelection: true
        ) { result in
            if case .success(let urls) = result {
                store.importExportFiles(urls: urls)
            }
        }
    }
}

// MARK: - 5. Apple Shortcuts & Auto-Sync Dedicated Screen

struct SettingsShortcutsScreen: View {
    var store: ImprovingStore
    let onBack: () -> Void

    @State private var shortcutNameDraft: String = "Sync Improving"
    @State private var shortcutDebounceTask: Task<Void, Never>? = nil
    @State private var autoRunShortcutToggle: Bool = false
    @State private var showShortcutsGuide: Bool = false
    @State private var copiedUrlToast: Bool = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                DetailSheetHeader(title: "Atajos y Auto-Sync", onBack: onBack)

                BevelCard {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 10) {
                            Image(systemName: "bolt.badge.automatic.fill")
                                .font(.system(size: 22, weight: .semibold))
                                .foregroundColor(BevelColors.skyBlue)
                                .frame(width: 38, height: 38)
                                .background(Circle().fill(BevelColors.skySoftBg))
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Atajos de Apple · Sync Automática")
                                    .font(ImprovingFont.cardTitle(15.5))
                                    .foregroundColor(BevelColors.textPrimary)
                                Text("Sin cuenta Apple Developer · 100 % automático en segundo plano")
                                    .font(ImprovingFont.caption(11.5))
                                    .foregroundColor(BevelColors.greenPrimary)
                            }
                            Spacer()
                        }

                        HStack(spacing: 6) {
                            Image(systemName: store.isAutoSyncing ? "arrow.triangle.2.circlepath" : "checkmark.circle.fill")
                                .font(.system(size: 12))
                                .foregroundColor(store.isAutoSyncing ? BevelColors.amberStart : BevelColors.skyBlue)
                            Text(store.autoSyncStatusText)
                                .font(ImprovingFont.caption(12))
                                .foregroundColor(BevelColors.textSecondary)
                                .lineLimit(2)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 10).fill(BevelColors.cardSubtle))

                        HStack(spacing: 10) {
                            Button {
                                store.updateShortcutSyncConfig(name: shortcutNameDraft, autoRunOnOpen: autoRunShortcutToggle)
                                store.triggerShortcutRefreshSync(userInitiated: true)
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "arrow.triangle.2.circlepath")
                                    Text(store.isAutoSyncing ? "Sincronizando…" : "Ejecutar Atajo")
                                }
                                .font(ImprovingFont.caption(12.5))
                                .fontWeight(.bold)
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 11)
                                .background(RoundedRectangle(cornerRadius: 12).fill(BevelColors.indigoEnd))
                            }

                            Button {
                                store.scanAutoSyncInboxIfNeeded(force: true, showBanner: true)
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "folder.badge.gearshape")
                                    Text("Leer carpeta")
                                }
                                .font(ImprovingFont.caption(12.5))
                                .fontWeight(.semibold)
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 11)
                                .background(RoundedRectangle(cornerRadius: 12).fill(BevelColors.floatingDarkButton))
                            }
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            Text("Nombre exacto de tu Atajo en iOS")
                                .font(ImprovingFont.caption(11))
                                .foregroundColor(BevelColors.textSecondary)
                            TextField("Sync Improving", text: $shortcutNameDraft)
                                .font(ImprovingFont.body(13))
                                .foregroundColor(BevelColors.textPrimary)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 9)
                                .background(RoundedRectangle(cornerRadius: 10).fill(BevelColors.cardSubtle))
                                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(BevelColors.cardBorder, lineWidth: 0.7))
                                .onSubmit {
                                    shortcutDebounceTask?.cancel()
                                    store.updateShortcutSyncConfig(name: shortcutNameDraft, autoRunOnOpen: autoRunShortcutToggle)
                                }
                                .onChange(of: shortcutNameDraft) { _, newVal in
                                    shortcutDebounceTask?.cancel()
                                    shortcutDebounceTask = Task {
                                        try? await Task.sleep(nanoseconds: 450_000_000)
                                        guard !Task.isCancelled else { return }
                                        await MainActor.run {
                                            store.updateShortcutSyncConfig(name: newVal, autoRunOnOpen: autoRunShortcutToggle)
                                        }
                                    }
                                }
                        }

                        Toggle("Abrir app Atajos al abrir / recargar", isOn: $autoRunShortcutToggle)
                            .font(ImprovingFont.caption(12.5))
                            .foregroundColor(BevelColors.textPrimary)
                            .onChange(of: autoRunShortcutToggle) { _, newVal in
                                store.updateShortcutSyncConfig(name: shortcutNameDraft, autoRunOnOpen: newVal)
                            }

                        if !autoRunShortcutToggle {
                            Text("Modo manual o programado activo: pulsa «Ejecutar Atajo» arriba o crea una automatización por hora del día en Atajos con «Sync Improving» para actualizar sin reabrir la app.")
                                .font(ImprovingFont.caption(11))
                                .foregroundColor(BevelColors.textSecondary)
                        }

                        Button {
                            showShortcutsGuide = true
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "sparkles")
                                Text("Ver guía de configuración de Atajos")
                            }
                            .font(ImprovingFont.caption(12))
                            .fontWeight(.semibold)
                            .foregroundColor(BevelColors.skyBlue)
                        }
                    }
                    .padding(16)
                }
                .padding(.horizontal, 16)
            }
            .padding(.bottom, 120)
        }
        .background(BevelColors.canvas)
        .onAppear {
            shortcutNameDraft = store.shortcutSyncName
            autoRunShortcutToggle = store.autoRunShortcutOnOpen
        }
        .sheet(isPresented: $showShortcutsGuide) {
            ShortcutsAutomationGuideSheet(
                copiedUrlToast: $copiedUrlToast,
                onSyncNow: { store.scanAutoSyncInboxIfNeeded(force: true) },
                onClose: { showShortcutsGuide = false }
            )
        }
    }
}

// MARK: - Step-by-Step Apple Shortcuts Setup Guide Sheet

struct ShortcutsAutomationGuideSheet: View {
    @Binding var copiedUrlToast: Bool
    let onSyncNow: () -> Void
    let onClose: () -> Void

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Atajos de Apple · Guía rápida")
                            .font(ImprovingFont.sectionTitle(19))
                            .foregroundColor(BevelColors.textPrimary)
                        Text("Sincroniza Apple Salud gratis y sin cuenta de desarrollador")
                            .font(ImprovingFont.caption(12))
                            .foregroundColor(BevelColors.greenPrimary)
                    }
                    Spacer()
                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(BevelColors.textSecondary)
                            .frame(width: 32, height: 32)
                            .background(Circle().fill(BevelColors.card))
                    }
                }
                .padding(.top, 8)

                guideCard(
                    step: "1",
                    title: "Un único atajo limpio: «Sync Improving»",
                    lines: [
                        "Elimina cualquier atajo anterior e importa el nuevo «Sync Improving».",
                        "Envía los 14 bloques clave de Apple Salud (incluyendo Temperatura de la muñeca nocturna) por URL codificada sin usar el portapapeles, evitando el aviso «Permitir pegar desde Atajos».",
                        "Recomendado: crea una automatización horaria en Atajos (por ejemplo a las 08:30 y 21:00) o pulsa «Ejecutar Atajo». Evita automatizaciones «Al abrir Improving» para que iOS no reabra la app en bucle."
                    ]
                )

                guideCard(
                    step: "2",
                    title: "Sincronización fluida y permisos de Salud",
                    lines: [
                        "Para actualizar al momento, pulsa «Ejecutar Atajo» aquí o toca «Sync Improving» desde tu pantalla de inicio.",
                        "En Ajustes → Privacidad y seguridad → Salud → Atajos, activa todos los permisos (en especial Temperatura de la muñeca, VFC, Sueño y Oxígeno en sangre).",
                        "Recuerda que Apple Watch Series 8/9/10/Ultra registra la temperatura de la muñeca al dormir con el Enfoque Descanso activo (necesita 5 noches para crear tu línea base)."
                    ]
                )

                guideCard(
                    step: "3",
                    title: "Alternativa: Carpeta Archivos o Health Auto Export",
                    lines: [
                        "También puedes guardar cualquier archivo JSON/TXT/XML directamente en Archivos → En mi iPhone → Improving (por ejemplo desde Health Auto Export o la acción «Guardar archivo» de Atajos).",
                        "Cada vez que abras Improving leerá los archivos nuevos automáticamente y mantendrá tu curva continua de energía y tus medias de 60 días."
                    ]
                )

                HStack(spacing: 10) {
                    Button {
                        if let url = URL(string: "shortcuts://") {
                            UIApplication.shared.open(url)
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.up.forward.app.fill")
                            Text("Abrir app Atajos")
                        }
                        .font(ImprovingFont.caption(13))
                        .fontWeight(.bold)
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(RoundedRectangle(cornerRadius: 14).fill(BevelColors.indigoEnd))
                    }

                    Button {
                        UIPasteboard.general.string = "improving://sync"
                        copiedUrlToast = true
                        onSyncNow()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: copiedUrlToast ? "checkmark" : "doc.on.doc")
                            Text(copiedUrlToast ? "URL copiada" : "Copiar URL Sync")
                        }
                        .font(ImprovingFont.caption(13))
                        .fontWeight(.semibold)
                        .foregroundColor(BevelColors.textPrimary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(RoundedRectangle(cornerRadius: 14).fill(BevelColors.card))
                        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(BevelColors.cardBorder, lineWidth: 0.8))
                    }
                }
            }
            .padding(18)
        }
        .background(BevelColors.sheetHeaderBg.ignoresSafeArea())
        .presentationDetents([.large])
    }

    private func guideCard(step: String, title: String, lines: [String]) -> some View {
        BevelCard(cornerRadius: 18) {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 8) {
                    Text(step)
                        .font(ImprovingFont.caption(12))
                        .fontWeight(.bold)
                        .foregroundColor(.white)
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(BevelColors.indigoEnd))
                    Text(title)
                        .font(ImprovingFont.cardTitle(14.5))
                        .foregroundColor(BevelColors.textPrimary)
                }
                ForEach(lines, id: \.self) { line in
                    HStack(alignment: .top, spacing: 7) {
                        Circle()
                            .fill(BevelColors.periwinkleStart)
                            .frame(width: 5, height: 5)
                            .padding(.top, 7)
                        Text(line)
                            .font(ImprovingFont.body(13))
                            .foregroundColor(BevelColors.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(15)
        }
    }
}
