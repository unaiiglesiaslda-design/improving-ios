import SwiftUI
import UIKit
import PhotosUI
import AppleWatchReader

// MARK: - 1. Perfil Biométrico Screen

struct SettingsProfileScreen: View {
    var store: ImprovingStore
    let onBack: () -> Void

    @State private var profileDraft: UserPhysiologyProfile = UserPhysiologyProfile()
    @State private var birthDateDraft: Date = Date()
    @State private var selectedAvatarPhoto: PhotosPickerItem? = nil
    @State private var savingAvatarPhoto: Bool = false
    @State private var showDeleteAvatarConfirm: Bool = false
    @State private var profileSavedBanner: Bool = false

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
                DetailSheetHeader(title: "Perfil biométrico", onBack: onBack)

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
                                Text("\(exactAge) años · \(profileDraft.sex.rawValue) · \(Int(profileDraft.heightCm.rounded())) cm · \(String(format: "%.1f", locale: AppFormatters.esLocale, profileDraft.weightKg)) kg")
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
                            .environment(\.locale, AppFormatters.esLocale)
                        }

                        HStack(spacing: 8) {
                            ForEach(BiologicalSexOption.allCases, id: \.self) { opt in
                                let active = profileDraft.sex == opt
                                Button {
                                    profileDraft.sex = opt
                                    profileSavedBanner = false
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
                            compactStepper(
                                "Altura",
                                "\(Int(profileDraft.heightCm.rounded())) cm",
                                onMinus: { profileDraft.heightCm = max(135, profileDraft.heightCm - 1) },
                                onPlus: { profileDraft.heightCm = min(220, profileDraft.heightCm + 1) }
                            )
                            compactStepper(
                                "Peso",
                                String(format: "%.1f kg", locale: AppFormatters.esLocale, profileDraft.weightKg),
                                onMinus: { profileDraft.weightKg = max(35, ((profileDraft.weightKg - 0.5) * 10).rounded() / 10) },
                                onPlus: { profileDraft.weightKg = min(180, ((profileDraft.weightKg + 0.5) * 10).rounded() / 10) }
                            )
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
                        Text("Calibración activa (\(AppDistributionChannel.displayName(for: store.hrvCalculationMethod))): VFC esperada \(expectedHrv) ms · Sueño objetivo \(sleepH)h \(String(format: "%02d", sleepM))m · IMC \(String(format: "%.1f", locale: AppFormatters.esLocale, norms.bmi)) (\(norms.bmiStatusLabel))")
                            .font(ImprovingFont.caption(11))
                            .foregroundColor(BevelColors.textMuted)
                    }
                    .padding(16)
                }
                .padding(.horizontal, 16)

                // Derived Physiological Norms Summary Card
                BevelCard {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("REFERENCIAS DERIVADAS DE TU PERFIL")
                            .font(ImprovingFont.microLabel(10.5))
                            .foregroundColor(BevelColors.textSecondary)

                        HStack {
                            Text("FC máx. Tanaka")
                                .font(ImprovingFont.body(13.5))
                                .foregroundColor(BevelColors.textSecondary)
                            Spacer()
                            Text("\(norms.maxHrBpm) ppm")
                                .font(ImprovingFont.cardTitle(14))
                                .monospacedDigit()
                                .foregroundColor(BevelColors.textPrimary)
                        }
                        Divider().background(BevelColors.divider)
                        HStack {
                            Text("Tasa metabólica basal (TMB)")
                                .font(ImprovingFont.body(13.5))
                                .foregroundColor(BevelColors.textSecondary)
                            Spacer()
                            Text("\(norms.bmrKcal) kcal")
                                .font(ImprovingFont.cardTitle(14))
                                .monospacedDigit()
                                .foregroundColor(BevelColors.textPrimary)
                        }
                        Divider().background(BevelColors.divider)
                        HStack {
                            Text("Sueño objetivo base")
                                .font(ImprovingFont.body(13.5))
                                .foregroundColor(BevelColors.textSecondary)
                            Spacer()
                            Text("\(sleepH)h \(String(format: "%02d", sleepM))m")
                                .font(ImprovingFont.cardTitle(14))
                                .monospacedDigit()
                                .foregroundColor(BevelColors.textPrimary)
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
            profileDraft = store.userProfile
            birthDateDraft = store.userProfile.birthDate
            profileSavedBanner = false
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
    }

    private func compactStepper(_ label: String, _ value: String, onMinus: @escaping () -> Void, onPlus: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label)
                .font(ImprovingFont.caption(11))
                .foregroundColor(BevelColors.textSecondary)
            HStack {
                Button {
                    AppHaptics.selection()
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
                    AppHaptics.selection()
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
}

// MARK: - 2. Motor Fisiológico y Calibración Screen

struct SettingsPhysiologyCalibrationScreen: View {
    var store: ImprovingStore
    let onBack: () -> Void
    let onOpenSensors: () -> Void

    var body: some View {
        let norms = store.personalizedNorms

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                DetailSheetHeader(title: "Motor fisiológico", onBack: onBack)

                // Card 1: HRV Calculation Method Selector & Baseline Maturity
                BevelCard {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 8) {
                            Image(systemName: "waveform.path.ecg")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundColor(BevelColors.greenPrimary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("PROTOCOLO DE CÁLCULO (VFC Y RECUPERACIÓN)")
                                    .font(ImprovingFont.microLabel(11))
                                    .foregroundColor(BevelColors.greenPrimary)
                                Text("Elige cómo calculamos tu VFC, pulso en reposo y Recuperación")
                                    .font(ImprovingFont.caption(11.5))
                                    .foregroundColor(BevelColors.textSecondary)
                            }
                        }

                        HStack(spacing: 6) {
                            ForEach(HRVCalculationMethod.allCases) { method in
                                let active = store.hrvCalculationMethod == method
                                Button {
                                    AppHaptics.selection()
                                    store.setHRVCalculationMethod(method)
                                } label: {
                                    VStack(spacing: 3) {
                                        Text(AppDistributionChannel.displayName(for: method))
                                            .font(ImprovingFont.caption(12))
                                            .fontWeight(.bold)
                                            .foregroundColor(active ? .white : BevelColors.textPrimary)
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.8)
                                        Text(method.pickerSubtitle)
                                            .font(ImprovingFont.microLabel(9))
                                            .foregroundColor(active ? .white.opacity(0.88) : BevelColors.textMuted)
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.78)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 10)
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

                        Text(AppDistributionChannel.subtitle(for: store.hrvCalculationMethod))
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
                                Text("Base reactiva (30 d)")
                                    .font(ImprovingFont.microLabel(9.5))
                                    .foregroundColor(BevelColors.textMuted)
                            }
                        }
                        .padding(.top, 2)

                        if store.hrvCalculationMethod == .bevel {
                            Divider().background(BevelColors.divider)
                            Toggle(isOn: Binding(
                                get: { store.useMindfulMorningHrv },
                                set: { store.setUseMindfulMorningHrv($0) }
                            )) {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text("Usar Mindfulness («Respirar») al despertar")
                                        .font(ImprovingFont.caption(12.5))
                                        .fontWeight(.semibold)
                                        .foregroundColor(BevelColors.textPrimary)
                                    Text("Si haces 1–3 min de Atención Plena tras despertar, prioriza esa serie RMSSD limpia.")
                                        .font(ImprovingFont.caption(11))
                                        .foregroundColor(BevelColors.textSecondary)
                                }
                            }
                            .tint(BevelColors.emeraldEnd)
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
                    .padding(16)
                }
                .padding(.horizontal, 16)

                // Card 2: Live Diagnostic of Active Sources & Fusion Today (moved cleanly out of Appearance!)
                BevelCard {
                    VStack(alignment: .leading, spacing: 11) {
                        Text("DIAGNÓSTICO DE FUENTES Y CALIBRACIÓN HOY")
                            .font(ImprovingFont.microLabel(11))
                            .foregroundColor(BevelColors.skyBlue)

                        diagRow("Protocolo VFC", value: AppDistributionChannel.shortLabel(for: store.hrvCalculationMethod), valueColor: BevelColors.greenPrimary)
                        diagRow("Ancla FCR", value: store.hrvCalculationMethod.rhrMethodLabel)
                        diagRow("Ventana base", value: "\(store.hrvCalculationMethod.baselineWindowDays) días")
                        diagRow("Fuente VFC hoy", value: HRVCalculationMethod.displayMethodLabel(store.currentDaySummary?.hrvMethodLabel) ?? "Sin lectura hoy")

                        if AppDistributionChannel.supportsProprietaryWearableProtocols,
                           let fusionLbl = store.currentDaySummary?.dualSensorFusionLabel, !fusionLbl.isEmpty {
                            diagRow("Fusión sensores hoy", value: fusionLbl, valueColor: BevelColors.emeraldEnd)
                        }

                        if let diag = store.currentDaySummary?.syncDiagnosticLine, !diag.isEmpty {
                            Text(diag)
                                .font(ImprovingFont.caption(11))
                                .foregroundColor(BevelColors.textSecondary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(RoundedRectangle(cornerRadius: 8).fill(BevelColors.cardSubtle))
                        }

                        if store.hrvCalculationMethod != .appleHealth,
                           let lbl = store.currentDaySummary?.hrvMethodLabel,
                           lbl.hasPrefix("SDNN") {
                            Text("Atajos de iOS solo exporta SDNN (sin serie latido a latido). Para RMSSD latido a latido: importa exportar.zip o conecta Salud en vivo.")
                                .font(ImprovingFont.caption(10.5))
                                .foregroundColor(BevelColors.textMuted)
                        }

                        Divider().background(BevelColors.divider)

                        diagRow("FC máx. Tanaka", value: "\(norms.maxHrBpm) ppm")
                        diagRow("Tasa metabólica basal", value: "\(norms.bmrKcal) kcal")

                        Button(action: onOpenSensors) {
                            HStack {
                                Image(systemName: "sensor.tag.radiowaves.forward.fill")
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .foregroundColor(BevelColors.skyBlue)
                                Text("Gestionar sensores y fuentes conectadas")
                                    .font(ImprovingFont.caption(12.5))
                                    .fontWeight(.semibold)
                                    .foregroundColor(BevelColors.textPrimary)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(BevelColors.textMuted)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(BevelColors.cardSubtle))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(16)
                }
                .padding(.horizontal, 16)
            }
            .padding(.bottom, 120)
        }
        .background(BevelColors.canvas)
    }

    private func diagRow(_ label: String, value: String, valueColor: Color = BevelColors.textPrimary) -> some View {
        HStack {
            Text(label)
                .font(ImprovingFont.body(13.5))
                .foregroundColor(BevelColors.textSecondary)
            Spacer()
            Text(value)
                .font(ImprovingFont.cardTitle(13))
                .monospacedDigit()
                .foregroundColor(valueColor)
                .multilineTextAlignment(.trailing)
        }
    }
}
