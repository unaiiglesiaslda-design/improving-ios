import SwiftUI
import UIKit
import PhotosUI
import UniformTypeIdentifiers
import AppleWatchReader
import WhoopBLE

private enum SettingsSection: String, CaseIterable, Identifiable {
    case perfil
    case sensores
    case inteligencia
    case alertasClima
    case aparienciaWidgets
    case datosCopias

    var id: String { rawValue }

    var title: String {
        switch self {
        case .perfil: return "Perfil y Calibración"
        case .sensores: return "Sensores y Dispositivos"
        case .inteligencia: return "Inteligencia Artificial"
        case .alertasClima: return "Alertas, Sueño y Clima"
        case .aparienciaWidgets: return "Apariencia y Widgets"
        case .datosCopias: return "Base de Datos y Copias"
        }
    }
}

private enum SettingsFileImportMode: Equatable {
    case healthExport
    case backupRestore
    case iCloudFolder
}

struct DispositivosScreen: View {
    var store: ImprovingStore
    let onBack: () -> Void

    @State private var selectedSection: SettingsSection? = nil
    @State private var activeFileImportMode: SettingsFileImportMode? = nil
    @State private var showShortcutsGuide = false
    @State private var copiedUrlToast = false
    @State private var apiKeyDraft: String = ""
    @State private var selectedModelDraft: String = "auto"
    @State private var shortcutNameDraft: String = "Sync Improving"
    @State private var shortcutDebounceTask: Task<Void, Never>? = nil
    @State private var autoRunShortcutToggle: Bool = false
    @State private var savedBanner: Bool = false
    @State private var widgetSyncToast: String? = nil
    @State private var widgetDiag: WidgetBridgeDiagnostic? = nil
    @State private var aiTestResult: (ok: Bool, text: String)? = nil
    @State private var testingAi: Bool = false
    @State private var profileSavedBanner: Bool = false
    @State private var darkToggle: Bool = BevelColors.isDarkMode

    // Editable Personal Physiology Profile + Avatar Photo Picker
    @State private var profileDraft: UserPhysiologyProfile = UserPhysiologyProfile()
    @State private var birthDateDraft: Date = Date()
    @State private var selectedAvatarPhoto: PhotosPickerItem? = nil
    @State private var savingAvatarPhoto: Bool = false
    @State private var showDeleteAvatarConfirm: Bool = false
    @State private var exportedBackupURL: URL? = nil
    @State private var isExportingBackup: Bool = false
    @State private var pendingBackupRestoreURL: URL? = nil
    @State private var backupStatusToast: (ok: Bool, text: String)? = nil
    @State private var showCoachMemorySheet: Bool = false
    @State private var googleIcsDraft: String = ""
    @State private var showGoogleIcsInput: Bool = false

    private var minBirthDate: Date {
        Calendar.current.date(byAdding: .year, value: -95, to: Date()) ?? Date()
    }
    private var maxBirthDate: Date {
        Calendar.current.date(byAdding: .year, value: -13, to: Date()) ?? Date()
    }

    var body: some View {
        let norms = WhoopPhysiologyEngine.computePersonalizedNorms(profile: profileDraft)
        let exactAge = Int(profileDraft.effectiveAgeYears.rounded(.down))
        let totalSleepMin = Int((norms.sleepTargetHours * 60.0).rounded())
        let sleepH = totalSleepMin / 60
        let sleepM = totalSleepMin % 60

        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let section = selectedSection {
                    DetailSheetHeader(title: section.title, onBack: {
                        if section == .perfil {
                            // Discard unconfirmed profile edits when leaving Perfil without tapping Guardar
                            profileDraft = store.userProfile
                            birthDateDraft = store.userProfile.birthDate
                            profileSavedBanner = false
                        }
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.88)) {
                            selectedSection = nil
                        }
                    })

                    switch section {
                    case .perfil:
                        profileEditorCard(norms: norms, exactAge: exactAge, sleepH: sleepH, sleepM: sleepM)
                    case .sensores:
                        WhoopDualSensorHubCard(store: store)
                            .padding(.horizontal, 16)
                        HelioStrapHubCard(store: store, telemetry: store.helioTelemetry)
                            .padding(.horizontal, 16)
                        appleHealthLiveCard()
                        shortcutsAutoSyncCard()
                    case .inteligencia:
                        aiEngineAndPrivacyCard()
                    case .alertasClima:
                        notificationsAndAlarmCard()
                        calendarSyncCard()
                        WeatherPhysiologyCard(store: store, compactForRecovery: false)
                            .padding(.horizontal, 16)
                    case .aparienciaWidgets:
                        appearanceAndSourcesCard(norms: norms)
                        widgetsDiagnosticsCard()
                    case .datosCopias:
                        SQLiteAndICloudSyncCard(
                            store: store,
                            onPickICloudFolder: { activeFileImportMode = .iCloudFolder }
                        )
                        .padding(.horizontal, 16)
                        manualBackupCard()
                    }
                } else {
                    DetailSheetHeader(title: "Ajustes", onBack: onBack)
                    settingsIndexOverview(norms: norms, exactAge: exactAge)
                }
            }
            .padding(.bottom, 120)
        }
        .id(selectedSection?.rawValue ?? "settings_index")
        .background(BevelColors.canvas)
        .onAppear {
            profileDraft = store.userProfile
            birthDateDraft = store.userProfile.birthDate
            apiKeyDraft = store.geminiApiKey
            selectedModelDraft = store.selectedGeminiModel
            shortcutNameDraft = store.shortcutSyncName
            autoRunShortcutToggle = store.autoRunShortcutOnOpen
            darkToggle = BevelColors.isDarkMode
            savedBanner = false
            profileSavedBanner = false
            widgetDiag = WidgetSnapshotStore.diagnosticStatus()
            store.refreshStorageAndCloudStatus()
            googleIcsDraft = store.googleCalendarIcsUrl
            if store.calendarSyncEnabled {
                Task { await store.refreshCalendarContext(force: false) }
            }
        }
        .onChange(of: birthDateDraft) { _, newDate in
            profileDraft.setBirthDate(newDate)
            profileSavedBanner = false
        }
        .onChange(of: selectedAvatarPhoto) { _, newItem in
            guard let item = newItem else { return }
            savingAvatarPhoto = true
            Task {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let savedName = ProfilePhotoStorage.savePickedImageData(data) {
                    await MainActor.run {
                        // Persist ONLY the avatar path on the committed profile so unrelated unsaved draft edits aren't silently saved
                        var committed = store.userProfile
                        committed.profilePhotoPath = savedName
                        store.updateProfile(committed)
                        profileDraft.profilePhotoPath = savedName
                        selectedAvatarPhoto = nil
                        savingAvatarPhoto = false
                        profileSavedBanner = true
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    }
                } else {
                    await MainActor.run {
                        selectedAvatarPhoto = nil
                        savingAvatarPhoto = false
                    }
                }
            }
        }
        .fileImporter(
            isPresented: Binding(
                get: { activeFileImportMode != nil },
                set: { if !$0 { activeFileImportMode = nil } }
            ),
            allowedContentTypes: {
                switch activeFileImportMode {
                case .healthExport: return [.zip, .xml, .json, .plainText, .commaSeparatedText, .data]
                case .backupRestore: return [.data, .json]
                case .iCloudFolder: return [.folder]
                case nil: return [.data]
                }
            }(),
            allowsMultipleSelection: activeFileImportMode == .healthExport
        ) { result in
            let mode = activeFileImportMode
            activeFileImportMode = nil
            switch mode {
            case .healthExport:
                if case .success(let urls) = result {
                    store.importExportFiles(urls: urls)
                }
            case .backupRestore:
                switch result {
                case .success(let urls):
                    if let first = urls.first {
                        pendingBackupRestoreURL = first
                    }
                case .failure(let err):
                    backupStatusToast = (false, err.localizedDescription)
                }
            case .iCloudFolder:
                switch result {
                case .success(let urls):
                    if let folderURL = urls.first {
                        switch store.linkICloudDriveFolder(url: folderURL) {
                        case .success(let msg):
                            backupStatusToast = (true, "✓ \(msg)")
                            UINotificationFeedbackGenerator().notificationOccurred(.success)
                        case .failure(let err):
                            backupStatusToast = (false, err.localizedDescription)
                        }
                    }
                case .failure(let err):
                    backupStatusToast = (false, err.localizedDescription)
                }
            case nil:
                break
            }
        }
        .alert(
            "¿Restaurar copia de seguridad?",
            isPresented: Binding(
                get: { pendingBackupRestoreURL != nil },
                set: { if !$0 { pendingBackupRestoreURL = nil } }
            )
        ) {
            Button("Restaurar y reemplazar", role: .destructive) {
                guard let url = pendingBackupRestoreURL else { return }
                pendingBackupRestoreURL = nil
                switch store.restoreFullBackup(from: url) {
                case .success(let msg):
                    profileDraft = store.userProfile
                    birthDateDraft = store.userProfile.birthDate
                    backupStatusToast = (true, "✓ \(msg)")
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                case .failure(let err):
                    backupStatusToast = (false, err.localizedDescription)
                }
            }
            Button("Cancelar", role: .cancel) {
                pendingBackupRestoreURL = nil
            }
        } message: {
            Text("Esta acción reemplazará todo tu historial actual, comidas, diario, analíticas, rutinas y chats por los datos de «\(pendingBackupRestoreURL?.lastPathComponent ?? "la copia")».")
        }
        .confirmationDialog(
            "¿Quitar tu foto de perfil?",
            isPresented: $showDeleteAvatarConfirm,
            titleVisibility: .visible
        ) {
            Button("Quitar foto", role: .destructive) {
                ProfilePhotoStorage.deleteSavedPhotos()
                var committed = store.userProfile
                committed.profilePhotoPath = nil
                store.updateProfile(committed)
                profileDraft.profilePhotoPath = nil
                selectedAvatarPhoto = nil
            }
            Button("Cancelar", role: .cancel) {}
        }
        .sheet(isPresented: $showShortcutsGuide) {
            ShortcutsAutomationGuideSheet(
                copiedUrlToast: $copiedUrlToast,
                onSyncNow: { store.scanAutoSyncInboxIfNeeded(force: true) },
                onClose: { showShortcutsGuide = false }
            )
        }
    }

    // MARK: - Settings Section Index Menu (Grouped Blocks)

    @ViewBuilder
    private func settingsIndexOverview(norms: PersonalizedPhysiologyNorms, exactAge: Int) -> some View {
        let openSection: (SettingsSection) -> Void = { target in
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            withAnimation(.spring(response: 0.28, dampingFraction: 0.88)) {
                selectedSection = target
            }
        }

        // Compact Live Profile + Hardware Status Summary Header Card
        BevelCard {
            VStack(alignment: .leading, spacing: 12) {
                Button {
                    openSection(.perfil)
                } label: {
                    HStack(spacing: 12) {
                        let committedProfile = store.userProfile
                        let committedAge = Int(committedProfile.effectiveAgeYears.rounded(.down))
                        UserProfileAvatarView(
                            photoPath: committedProfile.profilePhotoPath,
                            initials: committedProfile.initials,
                            size: 52,
                            showGradientRing: true,
                            ringWidth: 2.0
                        )
                        VStack(alignment: .leading, spacing: 3) {
                            Text(committedProfile.fullName.isEmpty ? "Tu Perfil Fisiológico" : committedProfile.fullName)
                                .font(ImprovingFont.cardTitle(16))
                                .foregroundColor(BevelColors.textPrimary)
                            Text("\(committedAge) años · \(Int(committedProfile.heightCm.rounded())) cm · \(String(format: "%.1f", locale: Locale(identifier: "es_ES"), committedProfile.weightKg)) kg · VFC \(store.hrvCalculationMethod.shortLabel)")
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

                // 3 Compact Live Status Pills (WHOOP chip observes ONLY LiveBleTelemetryState!)
                HStack(spacing: 8) {
                    Button { openSection(.sensores) } label: {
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

                    if !store.whoopConnected && (store.helioConnected || store.latestHelioHealthKitSyncDate != nil) {
                        HelioSettingsSummaryChip(
                            telemetry: store.helioTelemetry,
                            isConnected: store.helioConnected,
                            onTap: { openSection(.sensores) }
                        )
                    } else {
                        WhoopSettingsSummaryChip(
                            telemetry: store.liveBleTelemetry,
                            isConnected: store.whoopConnected,
                            onTap: { openSection(.sensores) }
                        )
                    }

                    Button { openSection(.datosCopias) } label: {
                        HStack(spacing: 4) {
                            Image(systemName: store.cloudSyncStatus.mode.isConfigured ? "icloud.fill" : "cylinder.split.1x2.fill")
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

        // Group 1: Cuenta y Sensores
        settingsSectionGroup(title: "CUENTA Y SENSORES") {
            settingsMenuRow(
                icon: "person.crop.circle.fill",
                iconColor: BevelColors.emeraldEnd,
                title: "Perfil y Calibración",
                subtitle: "Foto, biometría, FC máx. \(norms.maxHrBpm) ppm y TMB \(norms.bmrKcal) kcal",
                badge: nil
            ) { openSection(.perfil) }

            Divider().background(BevelColors.divider).padding(.leading, 52)

            settingsMenuRow(
                icon: "waveform.path.ecg.rectangle.fill",
                iconColor: BevelColors.redAlert,
                title: "Sensores y Dispositivos",
                subtitle: "WHOOP BLE, Apple Salud (VFC \(store.hrvCalculationMethod.shortLabel)) y Atajos",
                badge: store.whoopConnected ? "WHOOP ✓" : (store.healthKitAuthorized ? "Salud ✓" : nil),
                badgeColor: BevelColors.emeraldEnd
            ) { openSection(.sensores) }
        }

        // Group 2: Experiencia y Entorno
        settingsSectionGroup(title: "EXPERIENCIA Y ENTORNO") {
            settingsMenuRow(
                icon: store.isAIEnabled ? "sparkles" : "eye.slash.fill",
                iconColor: store.isAIEnabled ? BevelColors.indigoEnd : BevelColors.textSecondary,
                title: "Inteligencia Artificial",
                subtitle: "Motor \(store.coachAIEngine.fullTitle)",
                badge: store.coachAIEngine.shortTitle,
                badgeColor: store.isAIEnabled ? BevelColors.indigoEnd : BevelColors.textMuted
            ) { openSection(.inteligencia) }

            Divider().background(BevelColors.divider).padding(.leading, 52)

            settingsMenuRow(
                icon: "bell.badge.fill",
                iconColor: BevelColors.amberStart,
                title: "Alertas, Sueño y Clima",
                subtitle: "Alarma (\(String(format: "%02d:%02d", store.notificationSettings.smartAlarmHour, store.notificationSettings.smartAlarmMinute))), calendario (\(store.calendarSyncEnabled ? "activo" : "opcional")) y clima",
                badge: store.smartAlarmEnabled ? "Activa" : nil,
                badgeColor: BevelColors.amberStart
            ) { openSection(.alertasClima) }

            Divider().background(BevelColors.divider).padding(.leading, 52)

            settingsMenuRow(
                icon: "rectangle.grid.2x2.fill",
                iconColor: BevelColors.skyBlue,
                title: "Apariencia y Widgets",
                subtitle: "\(darkToggle ? "Modo oscuro" : "Modo claro"), Widgets y diagnóstico de fuentes",
                badge: nil
            ) { openSection(.aparienciaWidgets) }
        }

        // Group 3: Datos y Seguridad
        settingsSectionGroup(title: "DATOS Y SEGURIDAD") {
            settingsMenuRow(
                icon: "cylinder.split.1x2.fill",
                iconColor: BevelColors.greenPrimary,
                title: "Base de Datos y Copias",
                subtitle: "SQLite WAL (\(store.sqliteStats.formattedSize)) · \(store.cloudSyncStatus.mode.isConfigured ? "iCloud cifrado AES-256" : "Copias .improvingbak")",
                badge: store.sqliteStats.isWALModeActive ? "WAL" : "SQLite",
                badgeColor: BevelColors.emeraldEnd
            ) { openSection(.datosCopias) }
        }
    }

    private func settingsSectionGroup<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        let builtContent = content()
        return VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(ImprovingFont.microLabel(10.5))
                .foregroundColor(BevelColors.textMuted)
                .padding(.horizontal, 22)

            BevelCard {
                VStack(spacing: 0) {
                    builtContent
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private func settingsMenuRow(
        icon: String,
        iconColor: Color,
        title: String,
        subtitle: String,
        badge: String?,
        badgeColor: Color = BevelColors.emeraldEnd,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(width: 34, height: 34)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(iconColor))

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(ImprovingFont.cardTitle(14.5))
                        .foregroundColor(BevelColors.textPrimary)
                    Text(subtitle)
                        .font(ImprovingFont.caption(11.5))
                        .foregroundColor(BevelColors.textSecondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 6)

                if let badge {
                    Text(badge)
                        .font(ImprovingFont.microLabel(9.5))
                        .foregroundColor(badgeColor)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(badgeColor.opacity(0.14)))
                }

                Image(systemName: "chevron.right")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(BevelColors.textMuted)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Section Card Builders

    @ViewBuilder
    private func profileEditorCard(norms: PersonalizedPhysiologyNorms, exactAge: Int, sleepH: Int, sleepM: Int) -> some View {
        // Personal Physiological Profile & Photo Editor Card
                BevelCard {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 14) {
                            PhotosPicker(selection: $selectedAvatarPhoto, matching: .images, photoLibrary: .shared()) {
                                ZStack(alignment: .bottomTrailing) {
                                    UserProfileAvatarView(
                                        photoPath: profileDraft.profilePhotoPath,
                                        initials: profileDraft.initials,
                                        size: 64,
                                        showGradientRing: true,
                                        ringWidth: 2.4
                                    )
                                    Image(systemName: "camera.fill")
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundColor(.white)
                                        .frame(width: 22, height: 22)
                                        .background(Circle().fill(BevelColors.emeraldEnd))
                                        .overlay(Circle().strokeBorder(BevelColors.card, lineWidth: 1.8))
                                        .offset(x: 2, y: 2)
                                }
                            }

                            VStack(alignment: .leading, spacing: 3) {
                                Text(profileDraft.fullName.isEmpty ? "Tu Perfil Fisiológico" : profileDraft.fullName)
                                    .font(ImprovingFont.cardTitle(16))
                                    .foregroundColor(BevelColors.textPrimary)
                                Text("\(exactAge) años · \(profileDraft.sex.rawValue) · \(Int(profileDraft.heightCm.rounded())) cm · \(String(format: "%.1f", locale: Locale(identifier: "es_ES"), profileDraft.weightKg)) kg")
                                    .font(ImprovingFont.caption(11.5))
                                    .foregroundColor(BevelColors.textSecondary)

                                HStack(spacing: 8) {
                                    PhotosPicker(selection: $selectedAvatarPhoto, matching: .images, photoLibrary: .shared()) {
                                        Text(savingAvatarPhoto ? "Guardando…" : (profileDraft.profilePhotoPath != nil ? "Cambiar foto" : "Añadir foto"))
                                            .font(ImprovingFont.caption(11))
                                            .fontWeight(.semibold)
                                            .foregroundColor(BevelColors.skyBlue)
                                    }
                                    if profileDraft.profilePhotoPath != nil {
                                        Button("Quitar") {
                                            showDeleteAvatarConfirm = true
                                        }
                                        .font(ImprovingFont.caption(11))
                                        .foregroundColor(BevelColors.textMuted)
                                    }
                                }
                            }
                            Spacer()
                        }

                        HStack(spacing: 10) {
                            TextField("Nombre", text: $profileDraft.userName)
                                .font(ImprovingFont.body(13.5))
                                .foregroundColor(BevelColors.textPrimary)
                                .textInputAutocapitalization(.words)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 9)
                                .background(RoundedRectangle(cornerRadius: 10).fill(BevelColors.cardSubtle))
                            TextField("Apellido", text: $profileDraft.lastName)
                                .font(ImprovingFont.body(13.5))
                                .foregroundColor(BevelColors.textPrimary)
                                .textInputAutocapitalization(.words)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 9)
                                .background(RoundedRectangle(cornerRadius: 10).fill(BevelColors.cardSubtle))
                        }

                        HStack {
                            Text("Fecha de nacimiento")
                                .font(ImprovingFont.caption(12.5))
                                .foregroundColor(BevelColors.textSecondary)
                            Spacer()
                            DatePicker(
                                "",
                                selection: $birthDateDraft,
                                in: minBirthDate...maxBirthDate,
                                displayedComponents: .date
                            )
                            .labelsHidden()
                            .environment(\.locale, Locale(identifier: "es_ES"))
                        }

                        HStack(spacing: 8) {
                            ForEach(BiologicalSexOption.allCases, id: \.self) { opt in
                                let active = profileDraft.sex == opt
                                Button {
                                    profileDraft.sex = opt
                                } label: {
                                    Text(opt.rawValue)
                                        .font(ImprovingFont.caption(12))
                                        .fontWeight(.semibold)
                                        .foregroundColor(active ? .white : BevelColors.textSecondary)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 8)
                                        .background(RoundedRectangle(cornerRadius: 10).fill(active ? BevelColors.emeraldEnd : BevelColors.cardSubtle))
                                }
                            }
                        }

                        HStack(spacing: 10) {
                            compactStepper("Altura", "\(Int(profileDraft.heightCm.rounded())) cm",
                                           onMinus: { profileDraft.heightCm = max(135, profileDraft.heightCm - 1) },
                                           onPlus: { profileDraft.heightCm = min(220, profileDraft.heightCm + 1) })
                            compactStepper("Peso", String(format: "%.1f kg", locale: Locale(identifier: "es_ES"), profileDraft.weightKg),
                                           onMinus: { profileDraft.weightKg = max(35, ((profileDraft.weightKg - 0.5) * 10).rounded() / 10) },
                                           onPlus: { profileDraft.weightKg = min(180, ((profileDraft.weightKg + 0.5) * 10).rounded() / 10) })
                        }

                        HStack(spacing: 10) {
                            Button {
                                profileDraft.userName = profileDraft.userName.trimmingCharacters(in: .whitespacesAndNewlines)
                                profileDraft.lastName = profileDraft.lastName.trimmingCharacters(in: .whitespacesAndNewlines)
                                profileDraft.setBirthDate(birthDateDraft)
                                profileDraft.profileSetupVersion = 2
                                profileDraft.onboardingCompleted = true
                                store.updateProfile(profileDraft)
                                UINotificationFeedbackGenerator().notificationOccurred(.success)
                                profileSavedBanner = true
                            } label: {
                                Text("Guardar y recalcular métricas")
                                    .font(ImprovingFont.caption(12.5))
                                    .fontWeight(.bold)
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 10)
                                    .background(Capsule().fill(BevelColors.emeraldEnd))
                            }

                            if profileSavedBanner {
                                Label("Actualizado", systemImage: "checkmark.circle.fill")
                                    .font(ImprovingFont.caption(11.5))
                                    .foregroundColor(BevelColors.greenPrimary)
                            }
                            Spacer()
                        }

                        let expectedHrv = Int((norms.hrvExpectedMs * store.hrvCalculationMethod.hrvPopulationScale).rounded())
                        Text("Calibración activa (\(store.hrvCalculationMethod.displayName)): VFC esperada \(expectedHrv) ms · Sueño objetivo \(sleepH)h \(String(format: "%02d", sleepM))m · IMC \(String(format: "%.1f", locale: Locale(identifier: "es_ES"), norms.bmi)) (\(norms.bmiStatusLabel))")
                            .font(ImprovingFont.caption(11))
                            .foregroundColor(BevelColors.textMuted)
                    }
                    .padding(16)
                }
                .padding(.horizontal, 16)
    }

    @ViewBuilder
    private func shortcutsAutoSyncCard() -> some View {
                // Zero-Entitlement Automatic Sync via Apple Shortcuts (Atajos) & Files Folder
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

    @ViewBuilder
    private func appleHealthLiveCard() -> some View {
                // Apple Health Live & HRV Method Selector Card (Primary Signed HealthKit Source)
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
                                    activeFileImportMode = .healthExport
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
                                activeFileImportMode = .healthExport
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

                        // Selector de método de cálculo de VFC (Bevel vs WHOOP vs Apple Salud)
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 6) {
                                Image(systemName: "waveform.path.ecg")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundColor(BevelColors.greenPrimary)
                                Text("MÉTODO DE CÁLCULO DE VFC (HRV)")
                                    .font(ImprovingFont.microLabel(10.5))
                                    .foregroundColor(BevelColors.textMuted)
                            }

                            HStack(spacing: 6) {
                                ForEach(HRVCalculationMethod.allCases) { method in
                                    let active = store.hrvCalculationMethod == method
                                    Button {
                                        AppHaptics.selection()
                                        store.setHRVCalculationMethod(method)
                                    } label: {
                                        VStack(spacing: 2) {
                                            Text(method.displayName)
                                                .font(ImprovingFont.caption(12.5))
                                                .fontWeight(.bold)
                                                .foregroundColor(active ? .white : BevelColors.textPrimary)
                                            Text(method == .appleHealth ? "SDNN" : "RMSSD")
                                                .font(ImprovingFont.microLabel(9))
                                                .foregroundColor(active ? .white.opacity(0.85) : BevelColors.textMuted)
                                        }
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 9)
                                        .background(
                                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                                .fill(active ? BevelColors.emeraldEnd : BevelColors.cardSubtle)
                                        )
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                                .strokeBorder(active ? BevelColors.greenPrimary : BevelColors.cardBorder, lineWidth: 0.9)
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }

                            Text(store.hrvCalculationMethod.technicalSubtitle)
                                .font(ImprovingFont.caption(11.5))
                                .foregroundColor(BevelColors.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)

                            LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                                ForEach(store.hrvCalculationMethod.calibrationSummaryBadges, id: \.self) { badge in
                                    Text(badge)
                                        .font(ImprovingFont.microLabel(9.5))
                                        .foregroundColor(BevelColors.textPrimary)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.85)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 6)
                                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(BevelColors.cardSubtle))
                                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(BevelColors.cardBorder, lineWidth: 0.6))
                                }
                            }

                            let maturity = store.baselineMaturityStatus
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(maturity.isMature ? BevelColors.greenPrimary : BevelColors.amberStart)
                                    .frame(width: 7, height: 7)
                                Text(maturity.label)
                                    .font(ImprovingFont.caption(11.5))
                                    .fontWeight(.semibold)
                                    .foregroundColor(maturity.isMature ? BevelColors.greenPrimary : BevelColors.amberStart)
                                Spacer()
                                if store.hrvCalculationMethod.usesEwmaBaselineDecay {
                                    Text("EWMA reciente")
                                        .font(ImprovingFont.microLabel(9.5))
                                        .foregroundColor(BevelColors.textMuted)
                                }
                            }
                            .padding(.top, 2)

                            if store.hrvCalculationMethod == .bevel {
                                Toggle(isOn: Binding(
                                    get: { store.useMindfulMorningHrv },
                                    set: { store.setUseMindfulMorningHrv($0) }
                                )) {
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text("Usar Mindfulness («Respirar») al despertar")
                                            .font(ImprovingFont.caption(12))
                                            .fontWeight(.semibold)
                                            .foregroundColor(BevelColors.textPrimary)
                                        Text("Si haces 1–3 min de Atención Plena tras despertar, prioriza esa serie RMSSD limpia.")
                                            .font(ImprovingFont.caption(10.5))
                                            .foregroundColor(BevelColors.textSecondary)
                                    }
                                }
                                .tint(BevelColors.emeraldEnd)
                                .padding(.top, 4)
                            }

                            if let densityTip = store.hrvSamplingDensityDiagnostic.tipText {
                                HStack(alignment: .top, spacing: 6) {
                                    Image(systemName: "waveform.path.ecg")
                                        .font(.system(size: 12))
                                        .foregroundColor(BevelColors.amberStart)
                                        .padding(.top, 1)
                                    Text(densityTip)
                                        .font(ImprovingFont.caption(10.5))
                                        .foregroundColor(BevelColors.textSecondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .padding(9)
                                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(BevelColors.amberStart.opacity(0.09)))
                            }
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
    }

    @ViewBuilder
    private func aiEngineAndPrivacyCard() -> some View {
                // 4-Mode AI Engine Selector (Gemini | Híbrido | Apple Intelligence | Sin IA)
                BevelCard {
                    let appleStatus = AppleIntelligenceCoachService.availabilityStatus()
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 10) {
                            if store.isAIEnabled {
                                BevelMascotOrb(size: 26)
                            } else {
                                Image(systemName: "eye.slash.fill")
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .foregroundColor(BevelColors.textSecondary)
                                    .frame(width: 28, height: 28)
                                    .background(Circle().fill(BevelColors.cardSubtle))
                            }
                            VStack(alignment: .leading, spacing: 1) {
                                Text(store.isAIEnabled ? "MOTOR DE INTELIGENCIA ARTIFICIAL" : "INTELIGENCIA ARTIFICIAL")
                                    .font(ImprovingFont.microLabel(11))
                                    .foregroundColor(store.isAIEnabled ? BevelColors.greenPrimary : BevelColors.textSecondary)
                                Text(store.coachAIEngine.subtitle)
                                    .font(ImprovingFont.caption(11.5))
                                    .foregroundColor(BevelColors.textSecondary)
                            }
                        }

                        // 2x2 Engine Mode Grid
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                            ForEach(CoachAIEngine.allCases) { engine in
                                let active = store.coachAIEngine == engine
                                let accent: Color = {
                                    switch engine {
                                    case .gemini: return BevelColors.indigoEnd
                                    case .hybrid: return BevelColors.skyBlue
                                    case .appleIntelligence: return BevelColors.emeraldEnd
                                    case .disabled: return BevelColors.textSecondary
                                    }
                                }()
                                Button {
                                    AppHaptics.selection()
                                    withAnimation(.easeInOut(duration: 0.2)) {
                                        store.setCoachAIEngine(engine)
                                    }
                                } label: {
                                    HStack(spacing: 7) {
                                        Image(systemName: engine.icon)
                                            .font(.system(size: 13, weight: .bold))
                                            .foregroundColor(active ? .white : accent)
                                        Text(engine.shortTitle)
                                            .font(ImprovingFont.caption(12.5))
                                            .fontWeight(.bold)
                                            .foregroundColor(active ? .white : BevelColors.textPrimary)
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.85)
                                        Spacer(minLength: 0)
                                        if active {
                                            Image(systemName: "checkmark.circle.fill")
                                                .font(.system(size: 12))
                                                .foregroundColor(.white.opacity(0.92))
                                        }
                                    }
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 10)
                                    .background(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .fill(active ? accent : BevelColors.cardSubtle)
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .strokeBorder(active ? accent : BevelColors.cardBorder, lineWidth: 0.8)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        if store.coachAIEngine == .disabled {
                            HStack(alignment: .top, spacing: 8) {
                                Image(systemName: "checkmark.shield.fill")
                                    .font(.system(size: 13))
                                    .foregroundColor(BevelColors.textSecondary)
                                    .padding(.top, 1)
                                Text("Modo Sin IA activo: el Coach, las tarjetas automáticas y los asistentes de IA quedan ocultos en toda la app. Tus métricas, código de barras, tabla nutricional local y PDF siguen funcionando al 100 %. Puedes reactivarlo aquí en cualquier momento.")
                                    .font(ImprovingFont.caption(11.5))
                                    .foregroundColor(BevelColors.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .padding(11)
                            .background(RoundedRectangle(cornerRadius: 12).fill(BevelColors.cardSubtle))
                        }

                        if store.coachAIEngine.usesAppleIntelligence {
                            HStack(alignment: .top, spacing: 8) {
                                Image(systemName: appleStatus.isAvailable ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                                    .font(.system(size: 13))
                                    .foregroundColor(appleStatus.isAvailable ? BevelColors.greenPrimary : BevelColors.amberStart)
                                    .padding(.top, 1)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("Apple Intelligence (en el iPhone): \(appleStatus.badgeText)")
                                        .font(ImprovingFont.caption(12))
                                        .fontWeight(.bold)
                                        .foregroundColor(appleStatus.isAvailable ? BevelColors.greenPrimary : BevelColors.amberStart)
                                    Text(
                                        store.coachAIEngine == .appleIntelligence
                                            ? "Procesamiento 100 % local sin nube ni API Key. Las fotos de comida usan escáner local (código de barras, etiqueta OCR y BD española)."
                                            : "Usa Apple Intelligence en local para preguntas rápidas y resúmenes, y Gemini en la nube solo para fotos de comida, analíticas o análisis profundos."
                                    )
                                    .font(ImprovingFont.caption(11))
                                    .foregroundColor(BevelColors.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                            .padding(11)
                            .background(
                                RoundedRectangle(cornerRadius: 12)
                                    .fill(appleStatus.isAvailable ? BevelColors.greenSoftBg : BevelColors.amberSoftBg.opacity(0.65))
                            )
                        }

                        if store.coachAIEngine.allowsCloudGemini {
                            Divider().background(BevelColors.divider)

                            Text("CONFIGURACIÓN DE GOOGLE GEMINI")
                                .font(ImprovingFont.microLabel(10.5))
                                .foregroundColor(BevelColors.textSecondary)

                            SecureField("Pega tu API Key de Google Gemini (AIza...)", text: $apiKeyDraft)
                                .font(ImprovingFont.body(13.5))
                                .foregroundColor(BevelColors.textPrimary)
                                .padding(11)
                                .background(RoundedRectangle(cornerRadius: 12).fill(BevelColors.cardSubtle))
                                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(BevelColors.cardBorder, lineWidth: 0.8))

                            Text("Modelo Gemini")
                                .font(ImprovingFont.caption(12))
                                .foregroundColor(BevelColors.textSecondary)

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(GeminiCoachService.supportedModels, id: \.self) { m in
                                        let active = selectedModelDraft == m
                                        Button {
                                            selectedModelDraft = m
                                        } label: {
                                            Text(GeminiCoachService.displayLabel(for: m))
                                                .font(ImprovingFont.caption(12))
                                                .fontWeight(.semibold)
                                                .foregroundColor(active ? .white : BevelColors.textSecondary)
                                                .padding(.horizontal, 12)
                                                .padding(.vertical, 7)
                                                .background(Capsule().fill(active ? BevelColors.indigoEnd : BevelColors.cardSubtle))
                                        }
                                    }
                                }
                            }

                            HStack(spacing: 10) {
                                Button {
                                    store.updateGeminiConfig(apiKey: apiKeyDraft, model: selectedModelDraft)
                                    savedBanner = true
                                    aiTestResult = nil
                                } label: {
                                    Text("Guardar IA")
                                        .font(ImprovingFont.caption(12.5))
                                        .fontWeight(.bold)
                                        .foregroundColor(.white)
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 10)
                                        .background(Capsule().fill(BevelColors.emeraldEnd))
                                }

                                Button {
                                    store.updateGeminiConfig(apiKey: apiKeyDraft, model: selectedModelDraft)
                                    testingAi = true
                                    aiTestResult = nil
                                    let k = apiKeyDraft
                                    let m = selectedModelDraft
                                    Task {
                                        let res = await GeminiCoachService.shared.testGeminiConnection(apiKey: k, selectedModel: m)
                                        await MainActor.run {
                                            testingAi = false
                                            if res.ok, let resolved = res.resolvedModel, !resolved.isEmpty {
                                                selectedModelDraft = GeminiCoachService.supportedModels.contains(resolved) ? resolved : "auto"
                                                store.updateGeminiConfig(apiKey: k, model: resolved)
                                            }
                                            aiTestResult = (res.ok, res.detail)
                                        }
                                    }
                                } label: {
                                    HStack(spacing: 5) {
                                        if testingAi {
                                            ProgressView().scaleEffect(0.75).tint(.white)
                                        } else {
                                            Image(systemName: "bolt.horizontal.circle.fill")
                                        }
                                        Text(testingAi ? "Probando…" : "Probar conexión")
                                    }
                                    .font(ImprovingFont.caption(12.5))
                                    .fontWeight(.semibold)
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 13)
                                    .padding(.vertical, 10)
                                    .background(Capsule().fill(BevelColors.indigoEnd))
                                }
                                .disabled(testingAi)

                                Spacer()
                            }

                            if let tr = aiTestResult {
                                Text(tr.text)
                                    .font(ImprovingFont.caption(11.5))
                                    .fontWeight(.semibold)
                                    .foregroundColor(tr.ok ? BevelColors.greenPrimary : BevelColors.coralHigh)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 7)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(RoundedRectangle(cornerRadius: 10).fill(tr.ok ? BevelColors.greenSoftBg : BevelColors.coralSoftBg))
                            } else if savedBanner {
                                Label("Guardado", systemImage: "checkmark.circle.fill")
                                    .font(ImprovingFont.caption(12))
                                    .foregroundColor(BevelColors.greenPrimary)
                            }

                            Text("Tu API Key se guarda cifrada en el Llavero de iOS (Keychain), nunca en texto plano. En modo Auto detecta automáticamente el modelo Gemini activo para tu clave.")
                                .font(ImprovingFont.caption(11))
                                .foregroundColor(BevelColors.textMuted)

                            Divider().background(BevelColors.divider)

                            VStack(alignment: .leading, spacing: 9) {
                                Text("PRIVACIDAD DE LA IA")
                                    .font(ImprovingFont.microLabel(10.5))
                                    .foregroundColor(BevelColors.skyBlue)

                                Toggle(isOn: Binding(
                                    get: { store.cloudAIEnabled },
                                    set: { store.updateAIPrivacySettings(cloudAIEnabled: $0, allowKeylessFallback: store.allowKeylessAIFallback, redactPII: store.redactPIIFromAI) }
                                )) {
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text("Permitir consultas a Gemini en la nube")
                                            .font(ImprovingFont.body(13))
                                            .foregroundColor(BevelColors.textPrimary)
                                        Text("Desactívalo para usar únicamente el motor 100 % local en tu iPhone.")
                                            .font(ImprovingFont.caption(10.5))
                                            .foregroundColor(BevelColors.textMuted)
                                    }
                                }
                                .tint(BevelColors.emeraldEnd)

                                Toggle(isOn: Binding(
                                    get: { store.redactPIIFromAI },
                                    set: { store.updateAIPrivacySettings(cloudAIEnabled: store.cloudAIEnabled, allowKeylessFallback: store.allowKeylessAIFallback, redactPII: $0) }
                                )) {
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text("Anonimizar datos personales (PII)")
                                            .font(ImprovingFont.body(13))
                                            .foregroundColor(BevelColors.textPrimary)
                                        Text("Oculta tu nombre, fecha de nacimiento, notas del Diario y analíticas antes de enviar contexto a la IA.")
                                            .font(ImprovingFont.caption(10.5))
                                            .foregroundColor(BevelColors.textMuted)
                                    }
                                }
                                .tint(BevelColors.skyBlue)

                                Toggle(isOn: Binding(
                                    get: { store.allowKeylessAIFallback },
                                    set: { store.updateAIPrivacySettings(cloudAIEnabled: store.cloudAIEnabled, allowKeylessFallback: $0, redactPII: store.redactPIIFromAI) }
                                )) {
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text("Respaldo externo sin clave (proxy público)")
                                            .font(ImprovingFont.body(13))
                                            .foregroundColor(BevelColors.textPrimary)
                                        Text("Apagado por defecto por privacidad: solo actívalo si deseas usar un proveedor gratuito de terceros cuando no haya clave Gemini.")
                                            .font(ImprovingFont.caption(10.5))
                                            .foregroundColor(BevelColors.textMuted)
                                    }
                                }
                                .tint(BevelColors.amberStart)
                            }
                        }

                        if store.coachAIEngine != .disabled {
                            Divider().background(BevelColors.divider)

                            VStack(alignment: .leading, spacing: 9) {
                                Text("MENSAJES AUTOMÁTICOS DE LA IA")
                                    .font(ImprovingFont.microLabel(10.5))
                                    .foregroundColor(BevelColors.indigoEnd)

                                Toggle(isOn: Binding(
                                    get: { store.hideAiMessages },
                                    set: {
                                        AppHaptics.selection()
                                        store.setHideAiMessages($0)
                                    }
                                )) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Ocultar mensajes de la IA")
                                            .font(ImprovingFont.body(13))
                                            .foregroundColor(BevelColors.textPrimary)
                                        Text("Oculta automáticamente las tarjetas y avisos de IA en Inicio, Recuperación, Sueño y pantallas de detalle. La IA sigue activa para el Chat, Llamada de voz, Comidas y Fuerza.")
                                            .font(ImprovingFont.caption(10.5))
                                            .foregroundColor(BevelColors.textMuted)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                }
                                .tint(BevelColors.indigoEnd)
                            }

                            Divider().background(BevelColors.divider)

                            VStack(alignment: .leading, spacing: 9) {
                                HStack(spacing: 7) {
                                    Image(systemName: "brain.head.profile")
                                        .font(.system(size: 13, weight: .bold))
                                        .foregroundColor(BevelColors.skyBlue)
                                    Text("CONCIENCIA DEL COACH IA")
                                        .font(ImprovingFont.microLabel(10.5))
                                        .foregroundColor(BevelColors.skyBlue)
                                    Spacer()
                                    Text("\(store.activeCoachMemories.count) activos")
                                        .font(ImprovingFont.caption(11))
                                        .fontWeight(.semibold)
                                        .foregroundColor(BevelColors.textMuted)
                                }

                                Picker("Modo de memoria automática", selection: Binding(
                                    get: { store.coachAutoMemoryMode },
                                    set: { store.setCoachAutoMemoryMode($0) }
                                )) {
                                    ForEach(CoachAutoMemoryMode.allCases) { mode in
                                        Text(mode.displayName).tag(mode)
                                    }
                                }
                                .pickerStyle(.segmented)

                                Text(store.coachAutoMemoryMode.subtitle)
                                    .font(ImprovingFont.caption(11))
                                    .foregroundColor(BevelColors.textSecondary)

                                Button {
                                    AppHaptics.selection()
                                    showCoachMemorySheet = true
                                } label: {
                                    HStack {
                                        Text("Ver y gestionar conciencia del Coach")
                                            .font(ImprovingFont.caption(12.5))
                                            .fontWeight(.semibold)
                                            .foregroundColor(BevelColors.textPrimary)
                                        Spacer()
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 11, weight: .bold))
                                            .foregroundColor(BevelColors.textMuted)
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 10)
                                    .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(BevelColors.cardSubtle))
                                    .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(BevelColors.cardBorder, lineWidth: 0.7))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(16)
                }
                .padding(.horizontal, 16)
                .sheet(isPresented: $showCoachMemorySheet) {
                    CoachLongTermMemorySheet(store: store, onClose: { showCoachMemorySheet = false })
                }
    }

    @ViewBuilder
    private func appearanceAndSourcesCard(norms: PersonalizedPhysiologyNorms) -> some View {
                // Appearance & Profile
                BevelCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("APARIENCIA Y PERFIL")
                            .font(ImprovingFont.microLabel(11))
                            .foregroundColor(BevelColors.textSecondary)

                        Toggle("Modo oscuro", isOn: $darkToggle)
                            .font(ImprovingFont.body(14))
                            .foregroundColor(BevelColors.textPrimary)
                            .onChange(of: darkToggle) { _, newVal in
                                store.setDarkMode(newVal)
                            }

                        Divider().background(BevelColors.divider)

                        HStack {
                            Text("Método VFC").font(ImprovingFont.body(13.5)).foregroundColor(BevelColors.textSecondary)
                            Spacer()
                            Text(store.hrvCalculationMethod.shortLabel).font(ImprovingFont.cardTitle(13)).foregroundColor(BevelColors.greenPrimary)
                        }
                        HStack {
                            Text("Ancla FCR").font(ImprovingFont.body(13.5)).foregroundColor(BevelColors.textSecondary)
                            Spacer()
                            Text(store.hrvCalculationMethod.rhrMethodLabel).font(ImprovingFont.cardTitle(13)).foregroundColor(BevelColors.textPrimary)
                        }
                        HStack {
                            Text("Ventana base").font(ImprovingFont.body(13.5)).foregroundColor(BevelColors.textSecondary)
                            Spacer()
                            Text("\(store.hrvCalculationMethod.baselineWindowDays) días").font(ImprovingFont.cardTitle(13)).monospacedDigit().foregroundColor(BevelColors.textPrimary)
                        }
                        HStack {
                            Text("Fuente VFC hoy").font(ImprovingFont.body(13.5)).foregroundColor(BevelColors.textSecondary)
                            Spacer()
                            Text(store.currentDaySummary?.hrvMethodLabel ?? "Sin lectura hoy")
                                .font(ImprovingFont.cardTitle(13))
                                .foregroundColor(BevelColors.textPrimary)
                        }
                        if let fusionLbl = store.currentDaySummary?.dualSensorFusionLabel, !fusionLbl.isEmpty {
                            HStack {
                                Text("Fusión sensores hoy").font(ImprovingFont.body(13.5)).foregroundColor(BevelColors.textSecondary)
                                Spacer()
                                Text(fusionLbl)
                                    .font(ImprovingFont.cardTitle(12.5))
                                    .foregroundColor(BevelColors.emeraldEnd)
                            }
                        }
                        if let diag = store.currentDaySummary?.syncDiagnosticLine, !diag.isEmpty {
                            Text(diag)
                                .font(ImprovingFont.caption(11))
                                .foregroundColor(BevelColors.textSecondary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(RoundedRectangle(cornerRadius: 8).fill(BevelColors.cardSubtle))
                        }
                        if store.hrvCalculationMethod != .appleHealth, let lbl = store.currentDaySummary?.hrvMethodLabel, lbl.hasPrefix("SDNN") {
                            Text("Atajos de iOS solo exporta SDNN (sin serie latido a latido). Para RMSSD latido a latido: importa exportar.zip o conecta Salud en vivo.")
                                .font(ImprovingFont.caption(10.5))
                                .foregroundColor(BevelColors.textMuted)
                        }
                        HStack {
                            Text("FC máx. Tanaka").font(ImprovingFont.body(13.5)).foregroundColor(BevelColors.textSecondary)
                            Spacer()
                            Text("\(norms.maxHrBpm) ppm").font(ImprovingFont.cardTitle(14)).monospacedDigit().foregroundColor(BevelColors.textPrimary)
                        }
                        HStack {
                            Text("Tasa metabólica basal").font(ImprovingFont.body(13.5)).foregroundColor(BevelColors.textSecondary)
                            Spacer()
                            Text("\(norms.bmrKcal) kcal").font(ImprovingFont.cardTitle(14)).monospacedDigit().foregroundColor(BevelColors.textPrimary)
                        }

                        Divider().background(BevelColors.divider)

                        Button {
                            onBack()
                            store.replayOnboarding()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "sparkles.tv")
                                Text("Ver presentación inicial de nuevo")
                            }
                            .font(ImprovingFont.caption(12.5))
                            .fontWeight(.semibold)
                            .foregroundColor(BevelColors.skyBlue)
                        }
                    }
                    .padding(16)
                }
                .padding(.horizontal, 16)
    }

    @ViewBuilder
    private func widgetsDiagnosticsCard() -> some View {
                // Widgets Diagnostics & Live Sync Hub Card (diagnostic I/O cached off body!)
                BevelCard {
                    let diag = widgetDiag
                    VStack(alignment: .leading, spacing: 11) {
                        HStack(spacing: 8) {
                            Image(systemName: "rectangle.grid.2x2.fill")
                                .font(.system(size: 16))
                                .foregroundColor(BevelColors.skyBlue)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("WIDGETS EN PANTALLA DE INICIO Y BLOQUEO")
                                    .font(ImprovingFont.microLabel(11))
                                    .foregroundColor(BevelColors.skyBlue)
                                Text("Se sincronizan automáticamente al abrir, actualizar o cerrar la app")
                                    .font(ImprovingFont.caption(11.5))
                                    .foregroundColor(BevelColors.textSecondary)
                            }
                        }

                        if let diag {
                            HStack(spacing: 8) {
                                Image(systemName: diag.sharedContainerAvailable ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                    .foregroundColor(diag.sharedContainerAvailable ? BevelColors.greenPrimary : BevelColors.amberStart)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(diag.sharedContainerAvailable
                                        ? "Contenedor compartido activo (\(diag.resolvedGroup))"
                                        : "App Group sin provisionar en la firma (\(diag.resolvedGroup))")
                                        .font(ImprovingFont.caption(11.5))
                                        .fontWeight(.semibold)
                                        .foregroundColor(diag.sharedContainerAvailable ? BevelColors.greenPrimary : BevelColors.amberStart)
                                    if !diag.sharedContainerAvailable {
                                        Text("Si usas Sideloadly/AltStore/SideStore, asegúrate de firmar conservando App Groups para que el widget pueda leer los datos.")
                                            .font(ImprovingFont.caption(10.5))
                                            .foregroundColor(BevelColors.textMuted)
                                    } else if let updated = diag.lastUpdatedAt {
                                        Text("Última publicación en vivo: \(AppFormatters.hhmmssString(from: updated))")
                                            .font(ImprovingFont.caption(11))
                                            .foregroundColor(BevelColors.textSecondary)
                                    }
                                }
                                Spacer()
                            }
                            .padding(10)
                            .background(RoundedRectangle(cornerRadius: 12).fill(BevelColors.cardSubtle))
                        }

                        HStack(spacing: 10) {
                            Button {
                                store.publishWidgetSnapshot(triggerReload: true, forceReload: true)
                                widgetDiag = WidgetSnapshotStore.diagnosticStatus()
                                AppHaptics.success()
                                widgetSyncToast = "✓ Widgets actualizados (\(AppFormatters.hhmmssString(from: Date())))"
                            } label: {
                                Label("Actualizar Widgets ahora", systemImage: "arrow.triangle.2.circlepath")
                                    .font(ImprovingFont.caption(12.5))
                                    .fontWeight(.bold)
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 9)
                                    .background(Capsule().fill(BevelColors.indigoEnd))
                            }

                            if let toast = widgetSyncToast {
                                Text(toast)
                                    .font(ImprovingFont.caption(11.5))
                                    .foregroundColor(BevelColors.greenPrimary)
                            }
                        }
                    }
                    .padding(16)
                }
                .padding(.horizontal, 16)
    }

    @ViewBuilder
    private func notificationsAndAlarmCard() -> some View {
                // Smart Local Notifications & Wake Alarm Hub Card
                BevelCard {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 8) {
                            Image(systemName: "bell.badge.fill")
                                .font(.system(size: 16))
                                .foregroundColor(BevelColors.amberStart)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("NOTIFICACIONES Y ALARMA INTELIGENTE")
                                    .font(ImprovingFont.microLabel(11))
                                    .foregroundColor(BevelColors.amberStart)
                                Text("Gratis y locales en tu iPhone (Diario, Sueño y Despertar)")
                                    .font(ImprovingFont.caption(11.5))
                                    .foregroundColor(BevelColors.textSecondary)
                            }
                        }

                        VStack(spacing: 8) {
                            Toggle(isOn: Binding(
                                get: { store.notificationSettings.journalReminderEnabled },
                                set: { val in
                                    var cfg = store.notificationSettings
                                    cfg.journalReminderEnabled = val
                                    store.updateNotificationSettings(cfg, promptPermission: val)
                                }
                            )) {
                                Text("Recordatorio nocturno Diario")
                                    .font(ImprovingFont.body(13.5))
                                    .foregroundColor(BevelColors.textPrimary)
                            }
                            if store.notificationSettings.journalReminderEnabled {
                                HStack {
                                    Text("Hora del recordatorio")
                                        .font(ImprovingFont.caption(12))
                                        .foregroundColor(BevelColors.textSecondary)
                                    Spacer()
                                    DatePicker("", selection: Binding(
                                        get: {
                                            var c = DateComponents()
                                            c.hour = store.notificationSettings.journalReminderHour
                                            c.minute = store.notificationSettings.journalReminderMinute
                                            return Calendar.current.date(from: c) ?? Date()
                                        },
                                        set: { d in
                                            let c = Calendar.current.dateComponents([.hour, .minute], from: d)
                                            var cfg = store.notificationSettings
                                            cfg.journalReminderHour = c.hour ?? 22
                                            cfg.journalReminderMinute = c.minute ?? 0
                                            store.updateNotificationSettings(cfg, promptPermission: cfg.journalReminderEnabled)
                                        }
                                    ), displayedComponents: .hourAndMinute)
                                    .labelsHidden()
                                }
                            }
                        }

                        Divider().background(BevelColors.divider)

                        Toggle(isOn: Binding(
                            get: { store.notificationSettings.bedtimeReminderEnabled },
                            set: { val in
                                var cfg = store.notificationSettings
                                cfg.bedtimeReminderEnabled = val
                                store.updateNotificationSettings(cfg, promptPermission: val)
                            }
                        )) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Aviso de hora óptima de dormir")
                                    .font(ImprovingFont.body(13.5))
                                    .foregroundColor(BevelColors.textPrimary)
                                Text("Hoy acostarse \(store.computedSleepPlan.bedtimeLabel) (aviso \(store.computedSleepPlan.notifyLabel))")
                                    .font(ImprovingFont.caption(11.5))
                                    .foregroundColor(BevelColors.textSecondary)
                            }
                        }

                        Divider().background(BevelColors.divider)

                        VStack(spacing: 8) {
                            Toggle(isOn: Binding(
                                get: { store.smartAlarmEnabled },
                                set: { store.setSmartAlarmEnabled($0, promptPermission: true) }
                            )) {
                                Text("Alarma de despertar")
                                    .font(ImprovingFont.body(13.5))
                                    .foregroundColor(BevelColors.textPrimary)
                            }
                            if store.smartAlarmEnabled {
                                HStack {
                                    Text("Hora límite de despertar")
                                        .font(ImprovingFont.caption(12))
                                        .foregroundColor(BevelColors.textSecondary)
                                    Spacer()
                                    DatePicker("", selection: Binding(
                                        get: {
                                            var c = DateComponents()
                                            c.hour = store.notificationSettings.smartAlarmHour
                                            c.minute = store.notificationSettings.smartAlarmMinute
                                            return Calendar.current.date(from: c) ?? Date()
                                        },
                                        set: { d in
                                            let c = Calendar.current.dateComponents([.hour, .minute], from: d)
                                            var cfg = store.notificationSettings
                                            cfg.smartAlarmHour = c.hour ?? 7
                                            cfg.smartAlarmMinute = c.minute ?? 30
                                            store.updateNotificationSettings(cfg, promptPermission: store.smartAlarmEnabled || cfg.bedtimeReminderEnabled)
                                        }
                                    ), displayedComponents: .hourAndMinute)
                                    .labelsHidden()
                                }
                            }
                        }

                        Divider().background(BevelColors.divider)

                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 6) {
                                Image(systemName: "powersleep")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundColor(BevelColors.greenPrimary)
                                Text("DETECCIÓN AUTOMÁTICA DE SIESTAS")
                                    .font(ImprovingFont.microLabel(10.5))
                                    .foregroundColor(BevelColors.greenPrimary)
                            }

                            Toggle(isOn: Binding(
                                get: { store.notificationSettings.autoNapDetectionEnabled },
                                set: { val in
                                    var cfg = store.notificationSettings
                                    cfg.autoNapDetectionEnabled = val
                                    store.updateNotificationSettings(cfg, promptPermission: false)
                                    store.reconcileAllHistoryFromRawLayers()
                                }
                            )) {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text("Detectar siestas automáticamente")
                                        .font(ImprovingFont.body(13.5))
                                        .foregroundColor(BevelColors.textPrimary)
                                    Text("Combina WHOOP BLE y Apple Watch para identificar descansos diurnos reales de ≥ 20 min.")
                                        .font(ImprovingFont.caption(11))
                                        .foregroundColor(BevelColors.textSecondary)
                                }
                            }
                            .tint(BevelColors.emeraldEnd)

                            if store.notificationSettings.autoNapDetectionEnabled {
                                Toggle(isOn: Binding(
                                    get: { store.notificationSettings.requireNapConfirmation },
                                    set: { val in
                                        var cfg = store.notificationSettings
                                        cfg.requireNapConfirmation = val
                                        store.updateNotificationSettings(cfg, promptPermission: false)
                                        store.reconcileAllHistoryFromRawLayers()
                                    }
                                )) {
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text("Pedir confirmación en 1 toque")
                                            .font(ImprovingFont.body(13.5))
                                            .foregroundColor(BevelColors.textPrimary)
                                        Text("Muestra una tarjeta rápida para confirmar o descartar antes de sumar la siesta a tu energía y sueño.")
                                            .font(ImprovingFont.caption(11))
                                            .foregroundColor(BevelColors.textSecondary)
                                    }
                                }
                                .tint(BevelColors.skyBlue)

                                Toggle(isOn: Binding(
                                    get: { store.notificationSettings.napDetectionNotificationEnabled },
                                    set: { val in
                                        var cfg = store.notificationSettings
                                        cfg.napDetectionNotificationEnabled = val
                                        store.updateNotificationSettings(cfg, promptPermission: val)
                                    }
                                )) {
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text("Aviso interactivo al detectar siesta")
                                            .font(ImprovingFont.body(13.5))
                                            .foregroundColor(BevelColors.textPrimary)
                                        Text("Notificación local discreta con botones «Confirmar siesta» y «No era siesta» en pantalla bloqueada.")
                                            .font(ImprovingFont.caption(11))
                                            .foregroundColor(BevelColors.textSecondary)
                                    }
                                }
                                .tint(BevelColors.amberStart)
                            }

                            Divider().background(BevelColors.divider)

                            Toggle(isOn: Binding(
                                get: { store.notificationSettings.workoutFinishedNotificationEnabled },
                                set: { val in
                                    var cfg = store.notificationSettings
                                    cfg.workoutFinishedNotificationEnabled = val
                                    store.updateNotificationSettings(cfg, promptPermission: val)
                                }
                            )) {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text("Resumen personalizado al terminar entreno")
                                        .font(ImprovingFont.body(13.5))
                                        .foregroundColor(BevelColors.textPrimary)
                                    Text("Recibe al instante tu esfuerzo, energía restante y recomendación de recuperación; al tocarla abre el entreno.")
                                        .font(ImprovingFont.caption(11))
                                        .foregroundColor(BevelColors.textSecondary)
                                }
                            }
                            .tint(BevelColors.emeraldEnd)
                        }

                        Divider().background(BevelColors.divider)

                        HStack {
                            Text(store.notificationStatusText)
                                .font(ImprovingFont.caption(11.5))
                                .foregroundColor(BevelColors.greenPrimary)
                                .lineLimit(2)
                            Spacer()
                            Button {
                                store.triggerTestLocalNotification()
                            } label: {
                                Text("Probar (3 s)")
                                    .font(ImprovingFont.caption(12))
                                    .fontWeight(.bold)
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .background(Capsule().fill(BevelColors.indigoEnd))
                            }
                        }
                    }
                    .padding(16)
                }
                .padding(.horizontal, 16)
    }

    @ViewBuilder
    private func manualBackupCard() -> some View {
                // Full Backup & Restore Card (.improvingbak — essential for AltStore / SideStore / device migration!)
                BevelCard {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 8) {
                            Image(systemName: "externaldrive.badge.checkmark")
                                .font(.system(size: 16))
                                .foregroundColor(BevelColors.skyBlue)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("COPIA DE SEGURIDAD COMPLETA (.IMPROVINGBAK)")
                                    .font(ImprovingFont.microLabel(11))
                                    .foregroundColor(BevelColors.skyBlue)
                                Text("Exporta o restaura todo tu historial, comidas, diario, analíticas, rutinas, chats y fotos (sin incluir tu API Key).")
                                    .font(ImprovingFont.caption(11.5))
                                    .foregroundColor(BevelColors.textSecondary)
                            }
                        }

                        if let recoveryNotice = store.persistenceRecoveryNotice {
                            Text(recoveryNotice)
                                .font(ImprovingFont.caption(11.5))
                                .foregroundColor(BevelColors.amberStart)
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(RoundedRectangle(cornerRadius: 10).fill(BevelColors.amberSoftBg))
                        }

                        HStack(spacing: 10) {
                            Button {
                                guard !isExportingBackup else { return }
                                isExportingBackup = true
                                let snap = store.buildPersistedSnapshot()
                                Task {
                                    let res: Result<URL, Error> = await Task.detached(priority: .userInitiated) {
                                        do {
                                            let data = try JSONEncoder().encode(snap)
                                            let url = try AppBackupService.createBackupFile(snapshotData: data)
                                            return .success(url)
                                        } catch {
                                            return .failure(error)
                                        }
                                    }.value
                                    await MainActor.run {
                                        isExportingBackup = false
                                        switch res {
                                        case .success(let url):
                                            exportedBackupURL = url
                                            backupStatusToast = (true, "✓ Copia lista para guardar en Archivos o iCloud Drive.")
                                            UINotificationFeedbackGenerator().notificationOccurred(.success)
                                        case .failure(let error):
                                            backupStatusToast = (false, "Error al generar la copia: \(error.localizedDescription)")
                                        }
                                    }
                                }
                            } label: {
                                Label(isExportingBackup ? "Generando…" : "Generar copia", systemImage: "square.and.arrow.up")
                                    .font(ImprovingFont.caption(12.5))
                                    .fontWeight(.bold)
                                    .foregroundColor(.white)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 11)
                                    .background(Capsule().fill(BevelColors.emeraldEnd))
                            }
                            .disabled(isExportingBackup)

                            Button {
                                activeFileImportMode = .backupRestore
                            } label: {
                                Label("Restaurar copia", systemImage: "square.and.arrow.down")
                                    .font(ImprovingFont.caption(12.5))
                                    .fontWeight(.bold)
                                    .foregroundColor(BevelColors.textPrimary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 11)
                                    .background(Capsule().fill(BevelColors.cardSubtle))
                                    .overlay(Capsule().strokeBorder(BevelColors.cardBorder, lineWidth: 0.8))
                            }
                        }

                        if let shareURL = exportedBackupURL {
                            ShareLink(item: shareURL) {
                                Label("Guardar / Compartir \(shareURL.lastPathComponent)", systemImage: "folder.badge.plus")
                                    .font(ImprovingFont.caption(12.5))
                                    .fontWeight(.bold)
                                    .foregroundColor(.white)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 11)
                                    .background(Capsule().fill(BevelColors.indigoEnd))
                            }
                        }

                        if let toast = backupStatusToast {
                            Text(toast.text)
                                .font(ImprovingFont.caption(11.5))
                                .fontWeight(.semibold)
                                .foregroundColor(toast.ok ? BevelColors.greenPrimary : BevelColors.coralHigh)
                        }
                    }
                    .padding(16)
                }
                .padding(.horizontal, 16)
    }

    private func compactStepper(_ label: String, _ value: String, onMinus: @escaping () -> Void, onPlus: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(ImprovingFont.caption(11))
                .foregroundColor(BevelColors.textSecondary)
            HStack {
                Button {
                    UISelectionFeedbackGenerator().selectionChanged()
                    onMinus()
                    profileSavedBanner = false
                } label: {
                    Image(systemName: "minus")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(BevelColors.textPrimary)
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(BevelColors.trackGroove))
                }
                Spacer()
                Text(value)
                    .font(ImprovingFont.caption(12.5))
                    .fontWeight(.bold)
                    .monospacedDigit()
                    .foregroundColor(BevelColors.textPrimary)
                Spacer()
                Button {
                    UISelectionFeedbackGenerator().selectionChanged()
                    onPlus()
                    profileSavedBanner = false
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundColor(BevelColors.textPrimary)
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(BevelColors.trackGroove))
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(RoundedRectangle(cornerRadius: 10).fill(BevelColors.cardSubtle))
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private func calendarSyncCard() -> some View {
        let calSnap = store.calendarContextSnapshot
        let effPrivacy = store.effectiveCalendarPrivacyMode

        BevelCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "calendar.badge.clock")
                        .font(.system(size: 16))
                        .foregroundColor(BevelColors.skyBlue)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("SINCRONIZACIÓN DE CALENDARIO")
                            .font(ImprovingFont.microLabel(11))
                            .foregroundColor(BevelColors.skyBlue)
                        Text("Contexto real de Apple Calendar y Google Calendar para tu Coach IA y hora de dormir.")
                            .font(ImprovingFont.caption(11.5))
                            .foregroundColor(BevelColors.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    if store.calendarSyncEnabled {
                        Text("Activo")
                            .font(ImprovingFont.caption(10.5))
                            .fontWeight(.bold)
                            .foregroundColor(BevelColors.emeraldEnd)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(BevelColors.greenSoftBg))
                    }
                }

                if !store.calendarEventKitAuthorized {
                    Button {
                        AppHaptics.lightImpact()
                        Task { await store.connectAppleAndGoogleCalendar() }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "calendar.badge.plus")
                            Text("Conectar Apple y Google Calendar")
                        }
                        .font(ImprovingFont.caption(12.5))
                        .fontWeight(.bold)
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(BevelColors.skyBlue))
                    }
                    .buttonStyle(.plain)
                } else {
                    HStack(spacing: 8) {
                        Button {
                            AppHaptics.lightImpact()
                            Task { await store.refreshCalendarContext(force: true) }
                        } label: {
                            Label("Actualizar agenda", systemImage: "arrow.clockwise")
                                .font(ImprovingFont.caption(12))
                                .fontWeight(.semibold)
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(BevelColors.skyBlue))
                        }
                        .buttonStyle(.plain)

                        if store.calendarSyncEnabled {
                            Button {
                                AppHaptics.selection()
                                store.disconnectCalendarSync()
                            } label: {
                                Text("Pausar")
                                    .font(ImprovingFont.caption(12))
                                    .fontWeight(.semibold)
                                    .foregroundColor(BevelColors.textSecondary)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 9)
                                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(BevelColors.cardSubtle))
                            }
                            .buttonStyle(.plain)
                        } else {
                            Button {
                                AppHaptics.lightImpact()
                                Task { await store.connectAppleAndGoogleCalendar() }
                            } label: {
                                Text("Activar")
                                    .font(ImprovingFont.caption(12))
                                    .fontWeight(.semibold)
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 9)
                                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(BevelColors.emeraldEnd))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Text("Google Calendar funciona al instante si añades tu cuenta Google en Ajustes de iOS → Calendario → Cuentas, o pegando tu enlace secreto .ics abajo.")
                    .font(ImprovingFont.caption(10.5))
                    .foregroundColor(BevelColors.textMuted)
                    .fixedSize(horizontal: false, vertical: true)

                if !store.calendarStatusMessage.isEmpty {
                    Text(store.calendarStatusMessage)
                        .font(ImprovingFont.caption(11))
                        .foregroundColor(store.calendarEventKitDenied ? BevelColors.coralHigh : BevelColors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                // Device calendars selector
                if !store.availableDeviceCalendars.isEmpty && store.calendarSyncEnabled {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("CALENDARIOS INCLUIDOS")
                            .font(ImprovingFont.microLabel(10))
                            .foregroundColor(BevelColors.textMuted)
                        ForEach(store.availableDeviceCalendars.prefix(8)) { cal in
                            let selected = store.selectedCalendarIds.isEmpty || store.selectedCalendarIds.contains(cal.id)
                            Button {
                                AppHaptics.selection()
                                store.toggleCalendarSelection(cal.id)
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                        .font(.system(size: 14))
                                        .foregroundColor(selected ? BevelColors.skyBlue : BevelColors.textMuted)
                                    Text(cal.title)
                                        .font(ImprovingFont.caption(12))
                                        .foregroundColor(BevelColors.textPrimary)
                                        .lineLimit(1)
                                    Spacer()
                                    Text(cal.isGoogleLike ? "Google" : (cal.accountName.isEmpty ? "Apple" : cal.accountName))
                                        .font(ImprovingFont.caption(10))
                                        .foregroundColor(cal.isGoogleLike ? BevelColors.emeraldEnd : BevelColors.textMuted)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(Capsule().fill(BevelColors.cardSubtle))
                                }
                                .padding(.vertical, 4)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                // Optional Google .ics feed
                VStack(alignment: .leading, spacing: 6) {
                    Button {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            showGoogleIcsInput.toggle()
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "link")
                                .font(.system(size: 11.5))
                                .foregroundColor(BevelColors.skyBlue)
                            Text(store.googleCalendarIcsUrl.isEmpty ? "Añadir feed Google Calendar (.ics opcional)" : "Feed Google .ics configurado")
                                .font(ImprovingFont.caption(11.5))
                                .fontWeight(.semibold)
                                .foregroundColor(BevelColors.skyBlue)
                            Spacer()
                            Image(systemName: showGoogleIcsInput ? "chevron.up" : "chevron.down")
                                .font(.system(size: 10.5))
                                .foregroundColor(BevelColors.textMuted)
                        }
                    }
                    .buttonStyle(.plain)

                    if showGoogleIcsInput {
                        HStack(spacing: 8) {
                            TextField("https://calendar.google.com/calendar/ical/.../basic.ics", text: $googleIcsDraft)
                                .font(ImprovingFont.caption(11.5))
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .keyboardType(.URL)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                                .background(RoundedRectangle(cornerRadius: 9).fill(BevelColors.cardSubtle))

                            Button {
                                AppHaptics.lightImpact()
                                Task { await store.setGoogleCalendarIcsUrl(googleIcsDraft) }
                            } label: {
                                Text("Usar")
                                    .font(ImprovingFont.caption(11.5))
                                    .fontWeight(.bold)
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(RoundedRectangle(cornerRadius: 9).fill(BevelColors.skyBlue))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                // Privacy & AI permissions
                if store.calendarSyncEnabled {
                    Divider().background(BevelColors.divider)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("PRIVACIDAD HACIA EL COACH IA")
                            .font(ImprovingFont.microLabel(10))
                            .foregroundColor(BevelColors.textMuted)

                        HStack(spacing: 6) {
                            ForEach(CalendarPrivacyMode.allCases) { mode in
                                let active = store.calendarPrivacyMode == mode
                                Button {
                                    AppHaptics.selection()
                                    store.setCalendarPrivacyMode(mode)
                                } label: {
                                    Text(mode == .fullTitles ? "Títulos" : (mode == .categoriesOnly ? "Categorías" : "Off"))
                                        .font(ImprovingFont.caption(11.5))
                                        .fontWeight(.semibold)
                                        .foregroundColor(active ? .white : BevelColors.textSecondary)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 7)
                                        .background(RoundedRectangle(cornerRadius: 8).fill(active ? BevelColors.skyBlue : BevelColors.cardSubtle))
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        Text(effPrivacy.description)
                            .font(ImprovingFont.caption(10.5))
                            .foregroundColor(BevelColors.textMuted)
                            .fixedSize(horizontal: false, vertical: true)

                        if store.redactPIIFromAI && store.calendarPrivacyMode == .fullTitles {
                            Text("La redacción de privacidad global está activa: la IA recibe solo categorías y horarios.")
                                .font(ImprovingFont.caption(10.5))
                                .foregroundColor(BevelColors.amberStart)
                        }
                    }

                    Toggle(isOn: Binding(
                        get: { store.calendarAllowCoachWrites },
                        set: { store.setCalendarAllowCoachWrites($0) }
                    )) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Permitir que el Coach agende bloques")
                                .font(ImprovingFont.caption(12))
                                .fontWeight(.semibold)
                                .foregroundColor(BevelColors.textPrimary)
                            Text("Solo guarda entrenos o descansos cuando se lo pides (siempre con Deshacer).")
                                .font(ImprovingFont.caption(10.5))
                                .foregroundColor(BevelColors.textMuted)
                        }
                    }
                    .tint(BevelColors.skyBlue)

                    // Transparent preview of what the AI sees today
                    if effPrivacy != .disabled, let snap = calSnap {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("VISTA PREVIA PARA LA IA HOY")
                                .font(ImprovingFont.microLabel(10))
                                .foregroundColor(BevelColors.textMuted)
                            HStack(spacing: 8) {
                                Text("\(snap.todayBrief.eventCount) eventos · Carga \(snap.todayBrief.cognitiveLoadIndex)/100")
                                    .font(ImprovingFont.caption(11))
                                    .fontWeight(.semibold)
                                    .foregroundColor(BevelColors.textPrimary)
                                Spacer()
                                if let win = snap.todayBrief.bestWorkoutWindow {
                                    let ws = CalendarContextAnalyzer.hhmmFormatter.string(from: Date(timeIntervalSince1970: win.startEpoch))
                                    let we = CalendarContextAnalyzer.hhmmFormatter.string(from: Date(timeIntervalSince1970: win.endEpoch))
                                    Text("Hueco \(ws)–\(we)")
                                        .font(ImprovingFont.caption(10.5))
                                        .fontWeight(.semibold)
                                        .foregroundColor(BevelColors.emeraldEnd)
                                }
                            }
                            ForEach(snap.todayBrief.events.prefix(3)) { ev in
                                let st = CalendarContextAnalyzer.hhmmFormatter.string(from: Date(timeIntervalSince1970: ev.startEpoch))
                                Text("• \(ev.isAllDay ? "Todo el día" : st) — \(ev.promptTitle(privacyMode: effPrivacy))")
                                    .font(ImprovingFont.caption(10.5))
                                    .foregroundColor(BevelColors.textSecondary)
                                    .lineLimit(1)
                            }
                        }
                        .padding(9)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 10).fill(BevelColors.cardSubtle))
                    }
                }
            }
            .padding(16)
        }
        .padding(.horizontal, 16)
    }
}

// MARK: - Step-by-Step Apple Shortcuts Setup Guide Sheet

private struct ShortcutsAutomationGuideSheet: View {
    @Binding var copiedUrlToast: Bool
    let onSyncNow: () -> Void
    let onClose: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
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

private struct WhoopDualSensorHubCard: View {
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
        switch store.dualSensorFusionMode {
        case .autoBestOfBoth:
            return [
                FusionMatrixRow(title: "VFC RMSSD y FCR", source: "\(label) blindado 100 %", accent: BevelColors.emeraldEnd),
                FusionMatrixRow(title: "Fases y duración sueño", source: "Apple Watch (respaldo \(label))", accent: BevelColors.periwinkleStart),
                FusionMatrixRow(title: "Estrés y Batería 24/7", source: "\(label) + Watch sin huecos", accent: BevelColors.skyBlue),
                FusionMatrixRow(title: "GPS, VO₂ y Constantes", source: "Apple Watch + Salud", accent: BevelColors.amberStart)
            ]
        case .whoopPrimary:
            return [
                FusionMatrixRow(title: "VFC RMSSD y FCR", source: "\(label) blindado 100 %", accent: BevelColors.emeraldEnd),
                FusionMatrixRow(title: "Sueño y Recuperación", source: "\(label) 100 % estable", accent: BevelColors.periwinkleStart),
                FusionMatrixRow(title: "Estrés y Batería 24/7", source: "\(label) prioridad 24/7", accent: BevelColors.skyBlue),
                FusionMatrixRow(title: "SpO₂, Temp, GPS y Pasos", source: "Apple Watch complemento", accent: BevelColors.amberStart)
            ]
        case .appleWatchPrimary:
            return [
                FusionMatrixRow(title: "VFC RMSSD y FCR", source: "Apple Watch (respaldo \(label))", accent: BevelColors.periwinkleStart),
                FusionMatrixRow(title: "Fases de sueño", source: "Apple Watch (respaldo \(label))", accent: BevelColors.periwinkleStart),
                FusionMatrixRow(title: "Huecos sin reloj", source: "\(label) rellena carga/noches", accent: BevelColors.skyBlue),
                FusionMatrixRow(title: "GPS, VO₂ y Fuerza", source: "Apple Watch principal", accent: BevelColors.amberStart)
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

            WhoopBleClockDriftBanner(telemetry: store.liveBleTelemetry)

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
                    UIPasteboard.general.string = store.exportDualSensorDiagnosticsJson()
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
private struct WhoopSettingsSummaryChip: View {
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

/// Isolated `@Observable` card displaying native SQLite3 WAL database telemetry and AES-256-GCM encrypted iCloud sync controls.
private struct SQLiteAndICloudSyncCard: View {
    var store: ImprovingStore
    let onPickICloudFolder: () -> Void

    @State private var cloudActionToast: (ok: Bool, text: String)? = nil

    private static let lastSyncFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "es_ES")
        df.dateStyle = .short
        df.timeStyle = .short
        return df
    }()

    var body: some View {
        let stats = store.sqliteStats
        let cloud = store.cloudSyncStatus

        BevelCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "cylinder.split.1x2.fill")
                        .font(.system(size: 16))
                        .foregroundColor(BevelColors.emeraldEnd)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("SQLITE WAL Y COPIA CIFRADA EN ICLOUD")
                            .font(ImprovingFont.microLabel(11))
                            .foregroundColor(BevelColors.emeraldEnd)
                        Text("Almacenamiento incremental por día en SQLite3 WAL + bóveda cifrada AES-256-GCM en iCloud (clave en tu Llavero de iCloud).")
                            .font(ImprovingFont.caption(11.5))
                            .foregroundColor(BevelColors.textSecondary)
                    }
                }

                // Native SQLite3 WAL Telemetry Strip
                HStack(spacing: 8) {
                    sqliteStatChip(
                        title: "MOTOR",
                        value: stats.isWALModeActive ? "SQLite WAL" : "SQLite3",
                        accent: BevelColors.emeraldEnd
                    )
                    sqliteStatChip(
                        title: "DÍAS",
                        value: "\(stats.biometricDaysCount)",
                        accent: BevelColors.skyBlue
                    )
                    sqliteStatChip(
                        title: "WHOOP",
                        value: "\(stats.whoopCachedDaysCount)d",
                        accent: BevelColors.indigoEnd
                    )
                    sqliteStatChip(
                        title: "DISCO",
                        value: stats.formattedSize,
                        accent: BevelColors.textPrimary
                    )
                }

                // Encrypted iCloud Sync Status Row
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Image(systemName: cloud.mode.isConfigured ? "icloud.and.arrow.up.fill" : "icloud.slash")
                            .font(.system(size: 13))
                            .foregroundColor(cloud.mode.isConfigured ? BevelColors.skyBlue : BevelColors.textMuted)
                        Text(cloud.mode.badgeText)
                            .font(ImprovingFont.caption(12))
                            .fontWeight(.semibold)
                            .foregroundColor(BevelColors.textPrimary)
                        Spacer()
                        if cloud.isSyncing {
                            ProgressView()
                                .scaleEffect(0.75)
                        } else if let syncedAt = cloud.lastSyncedAt {
                            Text(Self.lastSyncFormatter.string(from: syncedAt))
                                .font(ImprovingFont.caption(10.5))
                                .monospacedDigit()
                                .foregroundColor(BevelColors.textMuted)
                        }
                    }

                    Text(cloud.statusMessage)
                        .font(ImprovingFont.caption(11))
                        .foregroundColor(BevelColors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 10).fill(BevelColors.cardSubtle))

                if cloud.mode.isConfigured {
                    HStack(spacing: 10) {
                        Button {
                            cloudActionToast = nil
                            store.syncEncryptedCloudBackupNow(force: true)
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        } label: {
                            Label("Sincronizar ahora", systemImage: "arrow.triangle.2.circlepath.icloud")
                                .font(ImprovingFont.caption(12))
                                .fontWeight(.bold)
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(Capsule().fill(BevelColors.skyBlue))
                        }
                        .disabled(cloud.isSyncing)

                        Button {
                            cloudActionToast = nil
                            store.restoreAndMergeFromEncryptedCloudNow { res in
                                switch res {
                                case .success(let msg):
                                    cloudActionToast = (true, "✓ \(msg)")
                                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                                case .failure(let err):
                                    cloudActionToast = (false, err.localizedDescription)
                                }
                            }
                        } label: {
                            Label("Restaurar / Fusionar", systemImage: "icloud.and.arrow.down")
                                .font(ImprovingFont.caption(12))
                                .fontWeight(.bold)
                                .foregroundColor(BevelColors.textPrimary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(Capsule().fill(BevelColors.cardSubtle))
                                .overlay(Capsule().strokeBorder(BevelColors.cardBorder, lineWidth: 0.8))
                        }
                        .disabled(cloud.isSyncing)
                    }

                    if case .linkedICloudDriveFolder = cloud.mode {
                        HStack(spacing: 12) {
                            Button {
                                onPickICloudFolder()
                            } label: {
                                Text("Cambiar carpeta iCloud Drive")
                                    .font(ImprovingFont.caption(11.5))
                                    .fontWeight(.semibold)
                                    .foregroundColor(BevelColors.skyBlue)
                            }
                            Spacer()
                            Button(role: .destructive) {
                                store.unlinkICloudDriveFolder()
                                cloudActionToast = nil
                            } label: {
                                Text("Desvincular")
                                    .font(ImprovingFont.caption(11.5))
                                    .fontWeight(.semibold)
                            }
                        }
                    }
                } else {
                    Button {
                        onPickICloudFolder()
                    } label: {
                        Label("Vincular carpeta de iCloud Drive", systemImage: "folder.badge.gearshape")
                            .font(ImprovingFont.caption(12.5))
                            .fontWeight(.bold)
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(Capsule().fill(BevelColors.skyBlue))
                    }
                }

                if let toast = cloudActionToast {
                    Text(toast.text)
                        .font(ImprovingFont.caption(11.5))
                        .fontWeight(.semibold)
                        .foregroundColor(toast.ok ? BevelColors.greenPrimary : BevelColors.coralHigh)
                }
            }
            .padding(16)
        }
    }

    @ViewBuilder
    private func sqliteStatChip(title: String, value: String, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(ImprovingFont.microLabel(9))
                .foregroundColor(BevelColors.textMuted)
            Text(value)
                .font(ImprovingFont.caption(11.5))
                .fontWeight(.bold)
                .monospacedDigit()
                .foregroundColor(accent)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 9).fill(BevelColors.cardSubtle))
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
                VStack(alignment: .leading, spacing: 14) {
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
                        Text("Máximo 24 bytes UTF-8 (límite BLE 4.0).")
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

private struct HelioSettingsSummaryChip: View {
    var telemetry: HelioLiveTelemetryState
    let isConnected: Bool
    let onTap: () -> Void

    var body: some View {
        let bpm = telemetry.liveHrBpm
        Button(action: onTap) {
            HStack(spacing: 4) {
                Circle()
                    .fill(isConnected ? BevelColors.emeraldEnd : BevelColors.skyBlue)
                    .frame(width: 6.5, height: 6.5)
                if isConnected, let bpm {
                    Text("Helio \(bpm)♥")
                        .font(ImprovingFont.caption(11))
                        .fontWeight(.semibold)
                        .monospacedDigit()
                        .foregroundColor(BevelColors.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                } else {
                    Text(isConnected ? "Helio ✓" : "Helio Salud")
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
            .background(RoundedRectangle(cornerRadius: 9).fill(BevelColors.cardSubtle))
        }
        .buttonStyle(.plain)
    }
}

struct HelioStrapHubCard: View {
    var store: ImprovingStore
    var telemetry: HelioLiveTelemetryState

    @State private var showSetupGuide: Bool = false
    @State private var showBleLogs: Bool = false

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
                        Text(telemetry.deviceName)
                            .font(ImprovingFont.cardTitle(15))
                            .foregroundColor(BevelColors.textPrimary)
                            .lineLimit(1)
                        Text("BLE estándar 0x180D + sincronización Zepp → Apple Salud")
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

                // Live Telemetry Strip (when connected via BLE or synced via Zepp HealthKit)
                if isConnected || store.latestHelioHealthKitSyncDate != nil {
                    HStack(spacing: 8) {
                        helioStatPill(
                            title: "FC EN DIRECTO",
                            value: telemetry.liveHrBpm.map { "\($0) ppm" } ?? (telemetry.skinContactLost ? "Sin contacto" : "--"),
                            icon: "heart.fill",
                            tint: telemetry.liveHrBpm != nil ? BevelColors.coralHigh : BevelColors.textMuted
                        )
                        helioStatPill(
                            title: "BATERÍA BLE",
                            value: telemetry.batteryPercent.map { "\($0)%" } ?? "--",
                            icon: "battery.75",
                            tint: (telemetry.batteryPercent ?? 100) <= 20 ? BevelColors.coralHigh : BevelColors.emeraldEnd
                        )
                        helioStatPill(
                            title: "APPLE SALUD",
                            value: store.latestHelioHealthKitSyncDate.map { AppFormatters.hhmm.string(from: $0) } ?? "Sin Zepp",
                            icon: "heart.text.square.fill",
                            tint: store.latestHelioHealthKitSyncDate != nil ? BevelColors.skyBlue : BevelColors.textMuted
                        )
                    }
                }

                if telemetry.modelNumber != nil || telemetry.firmwareRevision != nil || telemetry.manufacturerName != nil {
                    HStack(spacing: 8) {
                        if let m = telemetry.modelNumber {
                            Text("Modelo: \(m)")
                        }
                        if let fw = telemetry.firmwareRevision {
                            Text("FW: \(fw)")
                        }
                        if let mfg = telemetry.manufacturerName {
                            Text(mfg)
                        }
                    }
                    .font(ImprovingFont.caption(10.5))
                    .foregroundColor(BevelColors.textMuted)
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
                        Button {
                            AppHaptics.lightImpact()
                            store.scanForHelioStrap()
                        } label: {
                            Label("Buscar Helio Strap", systemImage: "dot.radiowaves.left.and.right")
                                .font(ImprovingFont.caption(12.5))
                                .fontWeight(.bold)
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(BevelColors.skyBlue))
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

                // Collapsible 3-step Setup Guide + BLE Logs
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
                        Text("1. En la app Zepp → Perfil → Amazfit Helio Strap → Monitorización de salud, activa «Empuje de frecuencia cardíaca» (Heart Rate Push).")
                        Text("2. En Zepp → Perfil → Añadir cuentas → Apple Salud, activa Sueño, Frecuencia cardíaca, VFC, Energía y Entrenamientos.")
                        Text("3. Pulsa «Buscar Helio Strap» aquí para recibir FC y R-R en directo en Hoy, Entrenos y Biofeedback.")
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
