import SwiftUI
import UIKit

// MARK: - 1. Inteligencia Artificial y Voz Screen

struct SettingsAIScreen: View {
    var store: ImprovingStore
    let onBack: () -> Void

    @State private var apiKeyDraft: String = ""
    @State private var selectedModelDraft: String = "auto"
    @State private var savedBanner: Bool = false
    @State private var aiTestResult: (ok: Bool, text: String)? = nil
    @State private var testingAi: Bool = false
    @State private var showCoachMemorySheet: Bool = false

    var body: some View {
        let appleStatus = AppleIntelligenceCoachService.availabilityStatus()

        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                DetailSheetHeader(title: "Inteligencia Artificial", onBack: onBack)

                BevelCard {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 10) {
                            if store.isAIEnabled {
                                BevelMascotOrb(size: 26, state: store.liveCoreMascotState())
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

                        // Engine Mode Grid (App Store: Apple Intelligence + Sin IA; Lab: full 4 modes)
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                            ForEach(CoachAIEngine.availableCases) { engine in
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
                            VStack(alignment: .leading, spacing: 10) {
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
                                            store.coachAIEngine == .appleIntelligence || !AppDistributionChannel.supportsCloudGemini
                                                ? "Procesamiento 100 % local en tu iPhone sin enviar tus datos a la nube. Incluye Coach biométrico, análisis de comidas (código de barras, OCR y BD nutricional), lectura local de analíticas y asistente de fuerza."
                                                : "Usa Apple Intelligence en local para preguntas rápidas y resúmenes, y Gemini en la nube solo para fotos de comida, analíticas o análisis profundos."
                                        )
                                        .font(ImprovingFont.caption(11))
                                        .foregroundColor(BevelColors.textSecondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                    }
                                }

                                if !AppDistributionChannel.supportsCloudGemini {
                                    HStack(spacing: 10) {
                                        Button {
                                            testingAi = true
                                            aiTestResult = nil
                                            Task {
                                                let st = AppleIntelligenceCoachService.availabilityStatus()
                                                let ok: Bool
                                                let msg: String
                                                if st.isAvailable {
                                                    let ping = await AppleIntelligenceCoachService.shared.askOnDeviceCoach(
                                                        prompt: "Responde en una frase breve: motor local listo.",
                                                        fullContextJson: store.buildBiometricContextJson().json,
                                                        history: [],
                                                        userName: store.userProfile.displayFirstName,
                                                        tone: store.coachPersonalityTone,
                                                        detailLevel: .breve,
                                                        memoryNotes: [],
                                                        goalMode: store.globalGoalMode,
                                                        dateIso: store.selectedDateIso,
                                                        isVoiceMode: true
                                                    )
                                                    if ping != nil {
                                                        ok = true
                                                        msg = "Apple Intelligence en tu iPhone respondió correctamente en modo 100 % privado."
                                                    } else {
                                                        ok = false
                                                        msg = "Apple Intelligence está cargando el modelo. Respaldo fisiológico local activo mientras tanto."
                                                    }
                                                } else {
                                                    ok = false
                                                    msg = "\(st.badgeText). En iPhones sin Apple Intelligence, Improving utiliza su motor fisiológico determinista local."
                                                }
                                                await MainActor.run {
                                                    testingAi = false
                                                    aiTestResult = (ok, msg)
                                                }
                                            }
                                        } label: {
                                            HStack(spacing: 5) {
                                                if testingAi {
                                                    ProgressView().scaleEffect(0.75).tint(.white)
                                                } else {
                                                    Image(systemName: "apple.intelligence")
                                                }
                                                Text(testingAi ? "Comprobando…" : "Probar Apple Intelligence")
                                            }
                                            .font(ImprovingFont.caption(12))
                                            .fontWeight(.semibold)
                                            .foregroundColor(.white)
                                            .padding(.horizontal, 13)
                                            .padding(.vertical, 8.5)
                                            .background(Capsule().fill(BevelColors.emeraldEnd))
                                        }
                                        .disabled(testingAi)
                                        .buttonStyle(.plain)
                                        Spacer()
                                    }

                                    if let tr = aiTestResult {
                                        Text(tr.text)
                                            .font(ImprovingFont.caption(11.5))
                                            .fontWeight(.semibold)
                                            .foregroundColor(tr.ok ? BevelColors.greenPrimary : BevelColors.amberStart)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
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
                                    let allowCloud = store.cloudAIEnabled
                                    let allowKeyless = store.allowKeylessAIFallback
                                    Task {
                                        let res = await GeminiCoachService.shared.testGeminiConnection(
                                            apiKey: k,
                                            selectedModel: m,
                                            allowCloudAI: allowCloud,
                                            allowKeylessFallback: allowKeyless
                                        )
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
            }
            .padding(.bottom, 120)
        }
        .background(BevelColors.canvas)
        .onAppear {
            apiKeyDraft = store.geminiApiKey
            selectedModelDraft = store.selectedGeminiModel
            savedBanner = false
        }
        .sheet(isPresented: $showCoachMemorySheet) {
            CoachLongTermMemorySheet(store: store, onClose: { showCoachMemorySheet = false })
        }
    }
}

// MARK: - 2. Notificaciones, Alarma y Siestas Screen

struct SettingsNotificationsScreen: View {
    var store: ImprovingStore
    let onBack: () -> Void

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                DetailSheetHeader(title: "Notificaciones y Alarma", onBack: onBack)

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
                                if store.notificationSettings.smartAlarmMode == .sleepGoal {
                                    let lat = min(max(store.circadianAndLatencySnapshot.estimatedLatencyMinutes ?? 12, 5), 30)
                                    let watchCfg = store.currentWatchAlarmConfig
                                    TimelineView(.periodic(from: .now, by: 30)) { ctx in
                                        let rec = watchCfg.recommendedSleepNeedWakeTime(from: ctx.date, latencyMinutes: lat)
                                        let isApplied = (store.notificationSettings.smartAlarmHour == rec.hour && store.notificationSettings.smartAlarmMinute == rec.minute)
                                        HStack(spacing: 8) {
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text("Recomendada ahora (\(rec.nowText)): \(rec.timeText)")
                                                    .font(ImprovingFont.caption(11.5))
                                                    .fontWeight(.semibold)
                                                    .monospacedDigit()
                                                    .foregroundColor(BevelColors.periwinkleStart)
                                                Text("Necesidad \(watchCfg.sleepNeedFormattedText) + \(lat) min · Ventana \(rec.windowRangeText)")
                                                    .font(ImprovingFont.caption(10.5))
                                                    .monospacedDigit()
                                                    .foregroundColor(BevelColors.textMuted)
                                            }
                                            Spacer(minLength: 4)
                                            Button {
                                                AppHaptics.selection()
                                                var cfg = store.notificationSettings
                                                cfg.smartAlarmHour = rec.hour
                                                cfg.smartAlarmMinute = rec.minute
                                                store.updateNotificationSettings(cfg, promptPermission: store.smartAlarmEnabled || cfg.bedtimeReminderEnabled)
                                            } label: {
                                                Text(isApplied ? "Aplicada ✓" : "Usar \(rec.timeText)")
                                                    .font(ImprovingFont.caption(11))
                                                    .fontWeight(.bold)
                                                    .monospacedDigit()
                                                    .foregroundColor(isApplied ? BevelColors.greenPrimary : .white)
                                                    .padding(.horizontal, 9)
                                                    .padding(.vertical, 5)
                                                    .background(Capsule().fill(isApplied ? BevelColors.greenPrimary.opacity(0.16) : BevelColors.indigoEnd))
                                            }
                                            .buttonStyle(.plain)
                                        }
                                        .padding(9)
                                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(BevelColors.periwinkleStart.opacity(0.10)))
                                    }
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
                                    Text(AppDistributionChannel.supportsProprietaryWearableProtocols
                                         ? "Combina WHOOP BLE, Helio Strap y Apple Watch para identificar descansos diurnos reales de ≥ 20 min."
                                         : "Analiza tus registros de sueño y pulso en reposo de Apple Salud para identificar descansos diurnos reales de ≥ 20 min.")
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
            .padding(.bottom, 120)
        }
        .background(BevelColors.canvas)
    }
}

// MARK: - 3. Calendario y Clima Screen

struct SettingsIntegrationsScreen: View {
    var store: ImprovingStore
    let onBack: () -> Void

    @State private var googleIcsDraft: String = ""
    @State private var showGoogleIcsInput: Bool = false

    var body: some View {
        let calSnap = store.calendarContextSnapshot
        let effPrivacy = store.effectiveCalendarPrivacyMode

        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                DetailSheetHeader(title: "Calendario y Clima", onBack: onBack)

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

                WeatherPhysiologyCard(store: store, compactForRecovery: false)
                    .padding(.horizontal, 16)
            }
            .padding(.bottom, 120)
        }
        .background(BevelColors.canvas)
        .onAppear {
            googleIcsDraft = store.googleCalendarIcsUrl
            if store.calendarSyncEnabled {
                Task { await store.refreshCalendarContext(force: false) }
            }
        }
    }
}

// MARK: - 4. Apariencia, Pestañas y Widgets Screen (100% Pure UI — Zero Physiology Clutter!)

struct SettingsAppearanceScreen: View {
    var store: ImprovingStore
    let onBack: () -> Void
    let onReturnToRoot: () -> Void

    @State private var darkToggle: Bool = BevelColors.isDarkMode
    @State private var widgetDiag: WidgetBridgeDiagnostic? = nil
    @State private var widgetSyncToast: String? = nil

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                DetailSheetHeader(title: "Apariencia y Widgets", onBack: onBack)

                // Pure Appearance & Navigation Tabs Card
                BevelCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("TEMA VISUAL Y BARRA INFERIOR")
                            .font(ImprovingFont.microLabel(11))
                            .foregroundColor(BevelColors.textSecondary)

                        Toggle("Modo oscuro", isOn: $darkToggle)
                            .font(ImprovingFont.body(14))
                            .foregroundColor(BevelColors.textPrimary)
                            .tint(BevelColors.indigoEnd)
                            .onChange(of: darkToggle) { _, newVal in
                                store.setDarkMode(newVal)
                            }

                        Divider().background(BevelColors.divider)

                        VStack(alignment: .leading, spacing: 8) {
                            Text("ESTILO DE BARRA INFERIOR")
                                .font(ImprovingFont.microLabel(10))
                                .foregroundColor(BevelColors.textMuted)
                            HStack(spacing: 8) {
                                ForEach(BottomBarNavigationStyle.allCases) { navStyle in
                                    let selected = (store.bottomBarStyle == navStyle)
                                    Button {
                                        AppHaptics.selection()
                                        withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) {
                                            store.setBottomBarStyle(navStyle)
                                        }
                                    } label: {
                                        VStack(alignment: .leading, spacing: 5) {
                                            HStack(spacing: 6) {
                                                Image(systemName: navStyle.icon)
                                                    .font(.system(size: 13.5, weight: .semibold))
                                                    .foregroundColor(selected ? .white : BevelColors.indigoEnd)
                                                Text(navStyle.title)
                                                    .font(ImprovingFont.caption(12.5))
                                                    .fontWeight(.bold)
                                                    .foregroundColor(selected ? .white : BevelColors.textPrimary)
                                                    .lineLimit(1)
                                                    .minimumScaleFactor(0.85)
                                                Spacer(minLength: 0)
                                                if selected {
                                                    Image(systemName: "checkmark.circle.fill")
                                                        .font(.system(size: 12.5))
                                                        .foregroundColor(.white.opacity(0.92))
                                                }
                                            }
                                            Text(navStyle.subtitle)
                                                .font(ImprovingFont.caption(10.5))
                                                .foregroundColor(selected ? .white.opacity(0.85) : BevelColors.textSecondary)
                                                .fixedSize(horizontal: false, vertical: true)
                                                .multilineTextAlignment(.leading)
                                        }
                                        .padding(11)
                                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                                        .background(
                                            RoundedRectangle(cornerRadius: 13, style: .continuous)
                                                .fill(selected ? BevelColors.indigoEnd : BevelColors.cardSubtle)
                                        )
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 13, style: .continuous)
                                                .strokeBorder(selected ? BevelColors.indigoEnd : BevelColors.cardBorder, lineWidth: 0.8)
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            Text("Ambas opciones viven en 1 solo nivel con burbuja Liquid Glass deslizante y arrastre continuo con el dedo.")
                                .font(ImprovingFont.caption(10.5))
                                .foregroundColor(BevelColors.textMuted)
                        }

                        Divider().background(BevelColors.divider)

                        VStack(alignment: .leading, spacing: 8) {
                            Text("PESTAÑAS VISIBLES")
                                .font(ImprovingFont.microLabel(10))
                                .foregroundColor(BevelColors.textMuted)
                            HStack(spacing: 5) {
                                ForEach(MainTab.allCases) { tab in
                                    let active = store.visibleTabs.contains(tab)
                                    let locked = active && store.visibleTabs.count <= 1
                                    Button {
                                        guard !locked else { return }
                                        AppHaptics.selection()
                                        store.toggleTabVisibility(tab)
                                    } label: {
                                        VStack(spacing: 4) {
                                            Image(systemName: tab.systemIcon)
                                                .font(.system(size: 13.5, weight: .semibold))
                                            Text(tab.label)
                                                .font(ImprovingFont.caption(10.5))
                                                .fontWeight(.semibold)
                                                .lineLimit(1)
                                                .minimumScaleFactor(0.75)
                                        }
                                        .foregroundColor(active ? .white : BevelColors.textSecondary)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 9)
                                        .background(
                                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                                .fill(active ? BevelColors.indigoEnd : BevelColors.cardSubtle)
                                        )
                                        .opacity(locked ? 0.72 : 1.0)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            Text("Elige qué pestañas mostrar en la barra inferior (siempre queda al menos una activa).")
                                .font(ImprovingFont.caption(10.5))
                                .foregroundColor(BevelColors.textMuted)
                        }

                        Divider().background(BevelColors.divider)

                        Button {
                            onReturnToRoot()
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

                // Widgets Diagnostics & Live Sync Hub Card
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
            .padding(.bottom, 120)
        }
        .background(BevelColors.canvas)
        .onAppear {
            darkToggle = BevelColors.isDarkMode
            widgetDiag = WidgetSnapshotStore.diagnosticStatus()
        }
    }
}
