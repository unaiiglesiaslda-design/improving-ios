import SwiftUI
import UIKit

// MARK: - Redesigned Settings Hub (Native NavigationStack Swipe-Back + Live Search + 4 Clean Groups)

struct DispositivosScreen: View {
    var store: ImprovingStore
    let onBack: () -> Void
    var onNavigate: (OverlayRoute) -> Void = { _ in }

    @State private var searchQuery: String = ""
    @State private var showLegalInfoSheet: Bool = false

    var body: some View {
        let norms = store.personalizedNorms
        let committedProfile = store.userProfile
        let committedAge = Int(committedProfile.effectiveAgeYears.rounded(.down))
        let searchResults = SettingsSearchCatalog.search(searchQuery)
        let isSearching = !searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                DetailSheetHeader(title: "Ajustes", onBack: onBack)

                // Live Search Bar
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(BevelColors.textMuted)
                    TextField(
                        AppDistributionChannel.supportsProprietaryWearableProtocols
                            ? "Buscar ajustes (VFC, alarma, WHOOP, Helio, iCloud…)"
                            : "Buscar ajustes (VFC, alarma, Salud, IA, iCloud…)",
                        text: $searchQuery
                    )
                        .font(ImprovingFont.body(13.5))
                        .foregroundColor(BevelColors.textPrimary)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    if !searchQuery.isEmpty {
                        Button {
                            searchQuery = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 15))
                                .foregroundColor(BevelColors.textMuted)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 13)
                .padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(BevelColors.card))
                .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(BevelColors.cardBorder, lineWidth: 0.7))
                .padding(.horizontal, 16)

                if isSearching {
                    settingsSearchResultsView(results: searchResults)
                } else {
                    settingsOverviewBody(
                        profile: committedProfile,
                        age: committedAge,
                        norms: norms
                    )
                }
            }
            .padding(.bottom, 120)
        }
        .background(BevelColors.canvas)
        .onAppear {
            store.refreshStorageAndCloudStatus()
        }
        .sheet(isPresented: $showLegalInfoSheet) {
            LegalAndMedicalInfoSheet(initialSection: .privacyAndTerms)
        }
    }

    // MARK: - Search Results

    @ViewBuilder
    private func settingsSearchResultsView(results: [SettingsSearchItem]) -> some View {
        if results.isEmpty {
            BevelCard {
                VStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 22, weight: .semibold))
                        .foregroundColor(BevelColors.textMuted)
                    Text("Sin resultados para «\(searchQuery)»")
                        .font(ImprovingFont.cardTitle(14))
                        .foregroundColor(BevelColors.textPrimary)
                    Text(
                        AppDistributionChannel.supportsProprietaryWearableProtocols
                            ? "Prueba con palabras como VFC, WHOOP, Helio, alarma, siesta, IA, modo oscuro, iCloud o caché."
                            : "Prueba con palabras como VFC, Salud, Bluetooth, alarma, siesta, IA, modo oscuro, iCloud o caché."
                    )
                        .font(ImprovingFont.caption(11.5))
                        .foregroundColor(BevelColors.textSecondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(20)
            }
            .padding(.horizontal, 16)
        } else {
            SettingsSectionGroupCard(title: "RESULTADOS (\(results.count))") {
                ForEach(results.indices, id: \.self) { idx in
                    let item = results[idx]
                    SettingsMenuRowView(
                        icon: item.icon,
                        iconColor: Color(hex: item.iconHex),
                        title: item.title,
                        subtitle: item.subtitle,
                        badge: item.sectionLabel,
                        badgeColor: Color(hex: item.iconHex)
                    ) {
                        onNavigate(item.route)
                    }
                    if idx < results.count - 1 {
                        Divider().background(BevelColors.divider).padding(.leading, 52)
                    }
                }
            }
        }
    }

    // MARK: - Grouped 4-Block Overview

    @ViewBuilder
    private func settingsOverviewBody(
        profile: UserPhysiologyProfile,
        age: Int,
        norms: PersonalizedPhysiologyNorms
    ) -> some View {
        // Compact Live Profile + Hardware/Storage Status Header Card
        BevelCard {
            VStack(alignment: .leading, spacing: 12) {
                Button {
                    AppHaptics.selection()
                    onNavigate(.settingsProfile)
                } label: {
                    HStack(spacing: 12) {
                        UserProfileAvatarView(
                            photoPath: profile.profilePhotoPath,
                            initials: profile.initials,
                            size: 52,
                            showGradientRing: true,
                            ringWidth: 2.0
                        )
                        VStack(alignment: .leading, spacing: 3) {
                            Text(profile.fullName.isEmpty ? "Tu Perfil Fisiológico" : profile.fullName)
                                .font(ImprovingFont.cardTitle(16))
                                .foregroundColor(BevelColors.textPrimary)
                            Text("\(age) años · \(Int(profile.heightCm.rounded())) cm · \(String(format: "%.1f", locale: AppFormatters.esLocale, profile.weightKg)) kg · VFC \(AppDistributionChannel.shortLabel(for: store.hrvCalculationMethod))")
                                .font(ImprovingFont.caption(11.5))
                                .foregroundColor(BevelColors.textSecondary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(BevelColors.textMuted)
                    }
                }
                .buttonStyle(.plain)

                // 3 Compact Live Status Pills (isolated telemetry observation!)
                HStack(spacing: 8) {
                    Button {
                        AppHaptics.selection()
                        onNavigate(.settingsAppleHealth)
                    } label: {
                        let watchStatus = store.currentSensorWearSnapshot.watchStatus
                        let healthDotColor: Color = {
                            if !store.healthKitAuthorized { return BevelColors.amberStart }
                            switch watchStatus {
                            case .worn: return BevelColors.emeraldEnd
                            case .offWrist: return BevelColors.amberStart
                            case .unknown: return BevelColors.skyBlue
                            }
                        }()
                        let healthPillLabel: String = {
                            if !store.healthKitAuthorized { return "Salud" }
                            switch watchStatus {
                            case .worn: return "Watch ✓"
                            case .offWrist: return "Watch off"
                            case .unknown: return "Salud ✓"
                            }
                        }()
                        HStack(spacing: 5) {
                            Circle()
                                .fill(healthDotColor)
                                .frame(width: 6.5, height: 6.5)
                            Text(healthPillLabel)
                                .font(ImprovingFont.caption(11))
                                .fontWeight(.semibold)
                                .foregroundColor(BevelColors.textPrimary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity)
                        .background(RoundedRectangle(cornerRadius: 9).fill(BevelColors.cardSubtle))
                    }
                    .buttonStyle(.plain)

                    if AppDistributionChannel.supportsProprietaryWearableProtocols {
                        if !store.whoopConnected && (store.helioConnected || store.helioHasSavedStrap || store.helioTelemetry.hasAuthKey || store.latestHelioHealthKitSyncDate != nil) {
                            HelioSettingsSummaryChip(
                                telemetry: store.helioTelemetry,
                                isConnected: store.helioConnected,
                                onTap: { onNavigate(.settingsHelio) }
                            )
                        } else {
                            WhoopSettingsSummaryChip(
                                telemetry: store.liveBleTelemetry,
                                isConnected: store.whoopConnected,
                                onTap: { onNavigate(.settingsWhoop) }
                            )
                        }
                    } else {
                        Button {
                            AppHaptics.selection()
                            onNavigate(.settingsHelio)
                        } label: {
                            HStack(spacing: 5) {
                                Circle()
                                    .fill(store.helioConnected ? BevelColors.emeraldEnd : BevelColors.textMuted)
                                    .frame(width: 6.5, height: 6.5)
                                Text(store.helioConnected ? (store.helioLiveHrBpm.map { "\($0) ppm" } ?? "BLE ✓") : "Sensor BLE")
                                    .font(ImprovingFont.caption(11))
                                    .fontWeight(.semibold)
                                    .monospacedDigit()
                                    .foregroundColor(BevelColors.textPrimary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 6)
                            .frame(maxWidth: .infinity)
                            .background(RoundedRectangle(cornerRadius: 9).fill(BevelColors.cardSubtle))
                        }
                        .buttonStyle(.plain)
                    }

                    Button {
                        AppHaptics.selection()
                        onNavigate(.settingsDataStorage)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: store.cloudSyncStatus.mode.isConfigured ? "icloud.fill" : "internaldrive.fill")
                                .font(.system(size: 10, weight: .semibold))
                                .foregroundColor(store.cloudSyncStatus.mode.isConfigured ? BevelColors.skyBlue : BevelColors.emeraldEnd)
                            Text(store.cloudSyncStatus.mode.isConfigured ? "iCloud ✓" : "SQLite \(store.sqliteStats.biometricDaysCount)d")
                                .font(ImprovingFont.caption(11))
                                .fontWeight(.semibold)
                                .monospacedDigit()
                                .foregroundColor(BevelColors.textPrimary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .frame(maxWidth: .infinity)
                        .background(RoundedRectangle(cornerRadius: 9).fill(BevelColors.cardSubtle))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(14)
        }
        .padding(.horizontal, 16)

        if let recoveryNotice = store.persistenceRecoveryNotice {
            Text(recoveryNotice)
                .font(ImprovingFont.caption(11.5))
                .foregroundColor(BevelColors.amberStart)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12).fill(BevelColors.amberSoftBg))
                .padding(.horizontal, 16)
        }

        // Bloque 1: Tú y tu Fisiología
        SettingsSectionGroupCard(title: "TÚ Y TU FISIOLOGÍA") {
            SettingsMenuRowView(
                icon: "person.crop.circle.fill",
                iconColor: BevelColors.emeraldEnd,
                title: "Perfil biométrico",
                subtitle: "Foto, biometría, FC máx. \(norms.maxHrBpm) ppm y TMB \(norms.bmrKcal) kcal"
            ) {
                onNavigate(.settingsProfile)
            }

            Divider().background(BevelColors.divider).padding(.leading, 52)

            SettingsMenuRowView(
                icon: "waveform.path.ecg",
                iconColor: BevelColors.greenPrimary,
                title: "Motor fisiológico y calibración",
                subtitle: "Protocolo \(AppDistributionChannel.displayName(for: store.hrvCalculationMethod)) · Base \(store.hrvCalculationMethod.baselineWindowDays)d",
                badge: AppDistributionChannel.shortLabel(for: store.hrvCalculationMethod),
                badgeColor: BevelColors.greenPrimary
            ) {
                onNavigate(.settingsPhysiology)
            }
        }

        // Bloque 2: Dispositivos y Fuentes
        SettingsSectionGroupCard(title: "DISPOSITIVOS Y FUENTES") {
            SettingsMenuRowView(
                icon: "sensor.tag.radiowaves.forward.fill",
                iconColor: BevelColors.redAlert,
                title: "Sensores y Apple Salud",
                subtitle: AppDistributionChannel.supportsProprietaryWearableProtocols
                    ? "WHOOP BLE, Helio Strap, Apple Health y Atajos"
                    : "Apple Health, sensores cardíacos Bluetooth y Atajos",
                badge: activeSensorBadge,
                badgeColor: BevelColors.emeraldEnd
            ) {
                onNavigate(.settingsSensors)
            }
        }

        // Bloque 3: Experiencia e Integraciones
        SettingsSectionGroupCard(title: "EXPERIENCIA E INTEGRACIONES") {
            SettingsMenuRowView(
                icon: store.isAIEnabled ? "sparkles" : "eye.slash.fill",
                iconColor: store.isAIEnabled ? BevelColors.indigoEnd : BevelColors.textSecondary,
                title: "Inteligencia Artificial y Voz",
                subtitle: store.hideAiMessages ? "\(store.coachAIEngine.fullTitle) · Tarjetas ocultas" : "Motor \(store.coachAIEngine.fullTitle)",
                badge: store.coachAIEngine.shortTitle,
                badgeColor: store.isAIEnabled ? BevelColors.indigoEnd : BevelColors.textMuted
            ) {
                onNavigate(.settingsAI)
            }

            Divider().background(BevelColors.divider).padding(.leading, 52)

            SettingsMenuRowView(
                icon: "bell.badge.fill",
                iconColor: BevelColors.amberStart,
                title: "Notificaciones, Alarma y Siestas",
                subtitle: "Alarma \(String(format: "%02d:%02d", store.notificationSettings.smartAlarmHour, store.notificationSettings.smartAlarmMinute)) · Siestas \(store.notificationSettings.autoNapDetectionEnabled ? "auto" : "manual")",
                badge: store.smartAlarmEnabled ? "Activa" : nil,
                badgeColor: BevelColors.amberStart
            ) {
                onNavigate(.settingsNotifications)
            }

            Divider().background(BevelColors.divider).padding(.leading, 52)

            SettingsMenuRowView(
                icon: "calendar.badge.clock",
                iconColor: BevelColors.skyBlue,
                title: "Calendario y Clima",
                subtitle: "Agenda (\(store.calendarSyncEnabled ? "activa" : "opcional")) y clima fisiológico",
                badge: store.calendarSyncEnabled ? "Activo" : nil,
                badgeColor: BevelColors.skyBlue
            ) {
                onNavigate(.settingsIntegrations)
            }

            Divider().background(BevelColors.divider).padding(.leading, 52)

            SettingsMenuRowView(
                icon: "rectangle.grid.2x2.fill",
                iconColor: Color(hex: 0x8B5CF6),
                title: "Apariencia, Pestañas y Widgets",
                subtitle: "\(store.isDarkModeActive ? "Modo oscuro" : "Modo claro"), \(store.visibleTabs.count) pestañas y Widgets"
            ) {
                onNavigate(.settingsAppearance)
            }
        }

        // Bloque 4: Datos y Seguridad
        SettingsSectionGroupCard(title: "DATOS Y SEGURIDAD") {
            let totalSize = store.storageBreakdown.totalAppDataBytes > 0
                ? SQLiteStorageBreakdown.formatBytes(store.storageBreakdown.totalAppDataBytes)
                : store.sqliteStats.formattedSize
            SettingsMenuRowView(
                icon: store.biometricAppLockEnabled ? "lock.shield.fill" : "internaldrive.fill",
                iconColor: BevelColors.emeraldEnd,
                title: "Seguridad, Almacenamiento e iCloud",
                subtitle: "\(store.biometricAppLockEnabled ? "Face ID activo · " : "")\(totalSize) · \(store.cloudSyncStatus.mode.isConfigured ? "iCloud AES-256" : "SQLite WAL y copias")",
                badge: store.biometricAppLockEnabled ? "Protegida" : (store.storageBreakdown.orphanMealPhotosCount > 0 ? "Optimizable" : (store.sqliteStats.isWALModeActive ? "WAL" : "SQLite")),
                badgeColor: store.biometricAppLockEnabled ? BevelColors.emeraldEnd : (store.storageBreakdown.orphanMealPhotosCount > 0 ? BevelColors.amberStart : BevelColors.emeraldEnd)
            ) {
                onNavigate(.settingsDataStorage)
            }

            Divider().background(BevelColors.divider).padding(.leading, 52)

            SettingsMenuRowView(
                icon: "doc.text.magnifyingglass",
                iconColor: BevelColors.skyBlue,
                title: "Privacidad, Términos y Fuentes clínicas",
                subtitle: "Aviso de bienestar, bibliografía científica y normas de comunidad"
            ) {
                showLegalInfoSheet = true
            }

            if AppDistributionChannel.supportsTestFlightUpdater {
                Divider().background(BevelColors.divider).padding(.leading, 52)

                let installed = AppUpdateChecker.installedVersionAndBuild()
                let pendingUpd = store.availableAppUpdate
                SettingsMenuRowView(
                    icon: pendingUpd != nil ? "arrow.down.app.fill" : "checkmark.seal.fill",
                    iconColor: pendingUpd != nil ? BevelColors.skyBlue : BevelColors.textSecondary,
                    title: pendingUpd != nil ? "Actualización disponible (v\(pendingUpd!.version))" : "Actualizaciones de Improving",
                    subtitle: pendingUpd != nil
                        ? "Instalada v\(installed.version) (#\(installed.build)) · Toca para abrir TestFlight"
                        : (store.appUpdateCheckInProgress
                            ? "Comprobando última build…"
                            : (store.lastAppUpdateStatusLabel ?? "v\(installed.version) (Build \(installed.build)) · Toca para comprobar")),
                    badge: pendingUpd != nil ? "Nueva" : nil,
                    badgeColor: BevelColors.skyBlue
                ) {
                    if pendingUpd != nil {
                        store.openTestFlightForUpdate()
                    } else {
                        Task { await store.checkForAppUpdate(force: true) }
                    }
                }
            }
        }
    }

    private var activeSensorBadge: String? {
        if AppDistributionChannel.supportsProprietaryWearableProtocols {
            if store.whoopConnected { return "WHOOP ✓" }
            if store.helioConnected { return "Helio ✓" }
        } else if store.helioConnected {
            return "BLE ✓"
        }
        if store.healthKitAuthorized { return "Salud ✓" }
        return nil
    }
}
