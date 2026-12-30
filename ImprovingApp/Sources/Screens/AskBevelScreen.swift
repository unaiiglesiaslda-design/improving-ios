import SwiftUI
import PhotosUI
import UIKit
import Speech
import AVFoundation

// MARK: - Ask Improving AI Screen (v1.18.0 Redesign + Interactive CORE Mascot + Slide-Over Drawer + 100% Functionality)

struct AskBevelScreen: View {
    @Environment(\.colorScheme) private var colorScheme
    var store: ImprovingStore
    let onClose: () -> Void
    let onOpenSettings: () -> Void

    @State private var inputText: String = ""
    @FocusState private var isComposerFocused: Bool
    @State private var selectedPhotoItem: PhotosPickerItem? = nil
    @State private var pendingImage: UIImage? = nil
    @State private var pendingJpegData: Data? = nil
    @State private var showDrawer: Bool = false
    @State private var showMemorySheet: Bool = false
    @State private var showPersonalityArchiveSheet: Bool = false
    @State private var personalitySheetInitialTab: Int = 0
    @State private var showLiveVoiceCall: Bool = false
    @State private var showMedicalLegalSheet: Bool = false
    @State private var copiedMessageId: String? = nil
    @State private var dictationBasePrefix: String = ""
    @State private var justCompletedGoal: Bool = false
    @State private var lastObservedActionCount: Int = 0
    @StateObject private var speechRecognizer = SpeechDictationController()
    @ObservedObject private var voiceSynth = CoachVoiceSynthesizer.shared

    private var hasUserConversation: Bool {
        !store.coachMessages.isEmpty
    }

    private var liveCoreState: CoreMascotState {
        CoreMascotState.resolve(
            recoveryPct: store.recoveryPercent,
            hasRecoveryData: store.dataAvailability.hasRecoveryData,
            isThinking: store.isCoachThinking,
            isVoiceCall: false,
            justCompletedGoal: justCompletedGoal,
            isSleepBedtimeActive: store.activeLightsOutDate() != nil,
            respectNightClock: false
        )
    }

    private var totalAppliedActionsCount: Int {
        store.coachMessages.reduce(0) { $0 + $1.appliedActions.filter { !$0.isUndone }.count }
    }

    var body: some View {
        let _ = colorScheme
        let userName = store.userProfile.displayFirstName.isEmpty ? "tú" : store.userProfile.displayFirstName
        let hasKey = !store.geminiApiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        ZStack {
            VStack(spacing: 0) {
                topNavigationBar(hasKey: hasKey)
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                    .padding(.bottom, 6)

                if !hasUserConversation {
                    emptyHeroView(userName: userName)
                } else {
                    activeConversationScrollView
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 0) {
                    // Dynamic Data-Aware 2-Up Suggestion Cards (only on empty state when keyboard is closed)
                    if !hasUserConversation && !isComposerFocused {
                        let suggestions = store.dynamicCoachSuggestions
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 11) {
                                ForEach(Array(suggestions.enumerated()), id: \.element.id) { idx, item in
                                    suggestionCard(
                                        index: idx,
                                        icon: item.icon,
                                        title: item.title,
                                        subtitle: item.subtitle
                                    ) {
                                        AppHaptics.selection()
                                        store.sendCoachPrompt(item.prompt)
                                    }
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.bottom, 10)
                        }
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                    }

                    if let errBanner = store.lastCoachErrorMessage {
                        coachErrorBanner(errBanner)
                            .padding(.horizontal, 16)
                            .padding(.bottom, 8)
                    }

                    composerCard(hasKey: hasKey)
                        .padding(.horizontal, 16)
                        .padding(.top, 4)
                        .padding(.bottom, 6)

                    if !isComposerFocused {
                        Button {
                            AppHaptics.selection()
                            showMedicalLegalSheet = true
                        } label: {
                            Text("Solo bienestar deportivo · No sustituye consejo médico")
                                .font(.system(size: 10, weight: .medium, design: .rounded))
                                .foregroundColor(AiRedesignPalette.textMuted)
                                .padding(.bottom, 6)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .background(
                    AiRedesignPalette.canvas
                        .opacity((hasUserConversation || isComposerFocused) ? 0.96 : 0.0)
                        .ignoresSafeArea(edges: .bottom)
                )
            }
            .animation(.spring(response: 0.30, dampingFraction: 0.88), value: isComposerFocused)

            // Full-Height Slide-Over Navigation Drawer (Zero Sheet Collisions!)
            if showDrawer {
                CoachNavigationDrawerView(
                    store: store,
                    onSelectThread: { id in
                        withAnimation(.spring(response: 0.32, dampingFraction: 0.90)) {
                            showDrawer = false
                        }
                        store.selectCoachThread(id)
                    },
                    onNewChat: {
                        AppHaptics.selection()
                        withAnimation(.spring(response: 0.32, dampingFraction: 0.90)) {
                            showDrawer = false
                        }
                        store.startNewCleanChat()
                    },
                    onOpenConsciousness: {
                        withAnimation(.spring(response: 0.30, dampingFraction: 0.90)) {
                            showDrawer = false
                        }
                        showMemorySheet = true
                    },
                    onOpenStyle: {
                        personalitySheetInitialTab = 0
                        withAnimation(.spring(response: 0.30, dampingFraction: 0.90)) {
                            showDrawer = false
                        }
                        showPersonalityArchiveSheet = true
                    },
                    onOpenArchive: {
                        personalitySheetInitialTab = 1
                        withAnimation(.spring(response: 0.30, dampingFraction: 0.90)) {
                            showDrawer = false
                        }
                        showPersonalityArchiveSheet = true
                    },
                    onOpenSettings: {
                        withAnimation(.spring(response: 0.30, dampingFraction: 0.90)) {
                            showDrawer = false
                        }
                        onOpenSettings()
                    },
                    onClose: {
                        withAnimation(.spring(response: 0.32, dampingFraction: 0.90)) {
                            showDrawer = false
                        }
                    }
                )
                .transition(.move(edge: .leading).combined(with: .opacity))
                .zIndex(20)
            }
        }
        .background(AiRedesignPalette.canvas.ignoresSafeArea())
        .onAppear {
            lastObservedActionCount = totalAppliedActionsCount
        }
        .onChange(of: totalAppliedActionsCount) { _, newCount in
            if newCount > lastObservedActionCount {
                triggerGoalCelebration()
            }
            lastObservedActionCount = newCount
        }
        .onChange(of: selectedPhotoItem) { _, newItem in
            guard let newItem else { return }
            Task {
                if let rawData = try? await newItem.loadTransferable(type: Data.self),
                   let uiImg = UIImage(data: rawData),
                   let jpg = MealPhotoStorage.prepareJpegData(from: uiImg, maxDimension: 1280, quality: 0.78) {
                    await MainActor.run {
                        pendingImage = uiImg
                        pendingJpegData = jpg
                    }
                }
            }
        }
        .sheet(isPresented: $showMemorySheet) {
            CoachLongTermMemorySheet(store: store, onClose: { showMemorySheet = false })
        }
        .sheet(isPresented: $showPersonalityArchiveSheet) {
            CoachPersonalityAndArchiveSheet(
                store: store,
                initialTab: personalitySheetInitialTab,
                onOpenSettings: {
                    showPersonalityArchiveSheet = false
                    onOpenSettings()
                },
                onClose: { showPersonalityArchiveSheet = false }
            )
        }
        .fullScreenCover(isPresented: $showLiveVoiceCall) {
            LiveVoiceCallView(store: store) {
                showLiveVoiceCall = false
            }
        }
        .sheet(isPresented: $showMedicalLegalSheet) {
            LegalAndMedicalInfoSheet(initialSection: .medicalAndSources)
        }
        .onDisappear {
            if speechRecognizer.isRecording {
                speechRecognizer.stopRecording()
            }
            if voiceSynth.speakingMessageId != nil {
                voiceSynth.stop()
            }
        }
    }

    // MARK: - Top Navigation Bar

    private func topNavigationBar(hasKey: Bool) -> some View {
        ZStack {
            // Centered Style Pill (`✨ Científico · Breve`)
            Button {
                AppHaptics.selection()
                personalitySheetInitialTab = 0
                showPersonalityArchiveSheet = true
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(hasKey ? AiRedesignPalette.activeGreen : AiRedesignPalette.primaryAccent)
                    Text("\(store.coachPersonalityTone.rawValue) · \(store.coachDetailLevel.rawValue)")
                        .font(ImprovingFont.caption(13))
                        .fontWeight(.semibold)
                        .foregroundColor(AiRedesignPalette.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .padding(.horizontal, 15)
                .frame(height: 40)
                .background(AiLiquidGlassCapsule(useLiveBlur: true))
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 92)
            .accessibilityLabel("Estilo del Coach IA")

            // Leading & Trailing Action Buttons
            HStack(spacing: 8) {
                AiCircleIconButton(
                    systemName: "line.3.horizontal",
                    size: 40,
                    iconSize: 15.5,
                    foreground: AiRedesignPalette.textPrimary
                ) {
                    isComposerFocused = false
                    AppHaptics.selection()
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.88)) {
                        showDrawer = true
                    }
                }
                .accessibilityLabel("Menú del Coach e historial")

                AiCircleIconButton(
                    systemName: "chevron.left",
                    size: 38,
                    iconSize: 13.5,
                    foreground: AiRedesignPalette.textSecondary
                ) {
                    AppHaptics.selection()
                    onClose()
                }
                .accessibilityLabel("Volver")

                Spacer(minLength: 0)

                if hasUserConversation {
                    AiCircleIconButton(
                        systemName: "square.and.pencil",
                        size: 38,
                        iconSize: 14,
                        foreground: AiRedesignPalette.textSecondary
                    ) {
                        AppHaptics.selection()
                        store.startNewCleanChat()
                    }
                    .accessibilityLabel("Nueva conversación")
                }

                AiCircleIconButton(
                    systemName: "phone",
                    size: 40,
                    iconSize: 15.5,
                    foreground: AiRedesignPalette.activeGreen
                ) {
                    launchLiveVoiceCall()
                }
                .accessibilityLabel("Iniciar llamada de voz en directo")
            }
        }
    }

    // MARK: - Empty Hero State with Interactive CORE Biometric Mascot

    private func emptyHeroView(userName: String) -> some View {
        let heroHeight: CGFloat = isComposerFocused ? 96 : 154
        return GeometryReader { geo in
            ScrollView(showsIndicators: false) {
                VStack(spacing: isComposerFocused ? 10 : 18) {
                    CoreMascotView(
                        state: liveCoreState,
                        height: heroHeight,
                        gazeOffset: isComposerFocused ? CGSize(width: 0, height: 5.5) : .zero,
                        interactive: true
                    )

                    VStack(spacing: isComposerFocused ? 4 : 7) {
                        if !isComposerFocused {
                            Text(store.dateLabel)
                                .font(ImprovingFont.caption(13.5))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                        }

                        Text(userName == "tú" ? "Hola, ¿qué necesitas?" : "Hola, \(userName).")
                            .font(.system(size: isComposerFocused ? 23 : 30, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                            .multilineTextAlignment(.center)

                        if !isComposerFocused {
                            Text("Pregúntame lo que sea o pídeme crear entrenos con series, registrar comidas o ajustar tu plan diario.")
                                .font(ImprovingFont.body(14))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                                .multilineTextAlignment(.center)
                                .lineSpacing(2)
                                .padding(.horizontal, 32)
                        }
                    }
                }
                .padding(.vertical, isComposerFocused ? 22 : 34)
                .frame(maxWidth: .infinity)
                .frame(minHeight: geo.size.height, alignment: .center)
            }
            .scrollClipDisabled()
            .scrollDismissesKeyboard(.interactively)
            .contentShape(Rectangle())
            .onTapGesture {
                isComposerFocused = false
                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
            }
        }
    }

    // MARK: - Active Conversation Feed

    private var activeConversationScrollView: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 14) {
                    ForEach(store.coachMessages) { msg in
                        coachMessageRow(msg)
                            .id(msg.id)
                    }

                    if store.isCoachThinking && (store.coachMessages.last?.text.isEmpty ?? true) {
                        HStack(alignment: .center, spacing: 10) {
                            CoreMascotView(
                                state: .analyzing,
                                height: 34,
                                interactive: false
                            )
                            .frame(width: 34, height: 38)

                            HStack(spacing: 9) {
                                ProgressView()
                                    .scaleEffect(0.82)
                                    .tint(AiRedesignPalette.primaryAccent)
                                Text("Analizando tus últimos 30 días y constantes…")
                                    .font(ImprovingFont.caption(12.5))
                                    .foregroundColor(AiRedesignPalette.textSecondary)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 11)
                            .background(
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .fill(AiRedesignPalette.card)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .strokeBorder(AiRedesignPalette.cardBorder, lineWidth: 0.8)
                            )
                            Spacer()
                        }
                        .id("thinking_indicator")
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: store.coachMessages.last?.text ?? "") { _, _ in
                if store.isCoachThinking, let last = store.coachMessages.last {
                    proxy.scrollTo(last.id, anchor: .bottom)
                }
            }
            .onChange(of: store.coachMessages.count) { _, _ in
                DispatchQueue.main.async {
                    if store.isCoachThinking {
                        withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo("thinking_indicator", anchor: .bottom) }
                    } else if let last = store.coachMessages.last {
                        withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo(last.id, anchor: .bottom) }
                    }
                }
            }
            .onChange(of: store.isCoachThinking) { _, thinking in
                DispatchQueue.main.async {
                    if thinking {
                        withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo("thinking_indicator", anchor: .bottom) }
                    } else if let last = store.coachMessages.last {
                        withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo(last.id, anchor: .bottom) }
                    }
                }
            }
            .onChange(of: isComposerFocused) { _, focused in
                guard focused else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                    if store.isCoachThinking {
                        withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo("thinking_indicator", anchor: .bottom) }
                    } else if let last = store.coachMessages.last {
                        withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo(last.id, anchor: .bottom) }
                    }
                }
            }
        }
    }

    // MARK: - Unified Multimodal Composer Card

    private func composerCard(hasKey: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if let img = pendingImage {
                HStack(spacing: 10) {
                    ZStack(alignment: .topTrailing) {
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 60, height: 60)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        Button {
                            pendingImage = nil
                            pendingJpegData = nil
                            selectedPhotoItem = nil
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 18))
                                .foregroundColor(.white)
                                .shadow(radius: 3)
                                .offset(x: 5, y: -5)
                        }
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Imagen adjunta")
                            .font(ImprovingFont.cardTitle(12.5))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                        Text("El Coach la analizará junto con tus métricas")
                            .font(ImprovingFont.caption(11))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                    }
                    Spacer()
                }
            }

            TextField(
                "",
                text: $inputText,
                prompt: Text("Pregunta a Improving lo que sea").foregroundColor(AiRedesignPalette.textSecondary),
                axis: .vertical
            )
            .focused($isComposerFocused)
            .lineLimit(1...4)
            .font(ImprovingFont.body(15.5))
            .foregroundColor(AiRedesignPalette.textPrimary)
            .tint(AiRedesignPalette.primaryAccent)
            .onSubmit { sendCurrentInput() }
            .padding(.horizontal, 2)
            .padding(.top, 2)

            if let voiceErr = speechRecognizer.errorMessage {
                HStack(spacing: 8) {
                    Image(systemName: "mic.slash.fill")
                        .font(.system(size: 11.5))
                        .foregroundColor(AiRedesignPalette.amberPillFg)
                    Text(voiceErr)
                        .font(ImprovingFont.caption(11.5))
                        .foregroundColor(AiRedesignPalette.amberPillFg)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Ajustes") {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }
                    .font(ImprovingFont.caption(11.5))
                    .fontWeight(.bold)
                    .foregroundColor(AiRedesignPalette.primaryAccent)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(AiRedesignPalette.amberPillBg))
            }

            if store.coachAIEngine == .appleIntelligence && pendingImage != nil {
                HStack(spacing: 8) {
                    Image(systemName: AppDistributionChannel.supportsCloudGemini ? "info.circle.fill" : "text.viewfinder")
                        .font(.system(size: 12))
                        .foregroundColor(AppDistributionChannel.supportsCloudGemini ? AiRedesignPalette.amberPillFg : AiRedesignPalette.primaryAccent)
                    Text(
                        AppDistributionChannel.supportsCloudGemini
                            ? "En modo local se leerá el texto visible (OCR) de la foto. Para análisis visual completo usa Híbrido."
                            : "Apple Vision extraerá el texto visible de tu imagen en local para que Apple Intelligence lo analice."
                    )
                        .font(ImprovingFont.caption(11))
                        .foregroundColor(AiRedesignPalette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if AppDistributionChannel.supportsCloudGemini {
                        Spacer(minLength: 4)
                        Button("Usar Híbrido") {
                            AppHaptics.selection()
                            store.setCoachAIEngine(.hybrid)
                        }
                        .font(ImprovingFont.caption(11))
                        .fontWeight(.bold)
                        .foregroundColor(AiRedesignPalette.primaryAccentOnSolid)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(AiRedesignPalette.primaryAccent))
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(AppDistributionChannel.supportsCloudGemini ? AiRedesignPalette.amberPillBg : AiRedesignPalette.bluePillBg))
            }

            HStack(spacing: 7) {
                PhotosPicker(selection: $selectedPhotoItem, matching: .images, photoLibrary: .shared()) {
                    HStack(spacing: 5) {
                        Image(systemName: "photo.badge.plus")
                            .font(.system(size: 12.5, weight: .medium))
                        Text("Foto")
                            .font(ImprovingFont.caption(12))
                            .fontWeight(.medium)
                    }
                    .foregroundColor(pendingImage != nil ? AiRedesignPalette.activeGreen : AiRedesignPalette.textPrimary)
                    .padding(.horizontal, 11)
                    .frame(height: 34)
                    .background(Capsule().fill(AiRedesignPalette.nestedTile))
                    .overlay(Capsule().strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.8))
                }

                Menu {
                    ForEach(CoachAIEngine.availableCases.filter { $0 != .disabled }) { eng in
                        Button {
                            AppHaptics.selection()
                            store.setCoachAIEngine(eng)
                        } label: {
                            if store.coachAIEngine == eng {
                                Label(eng.fullTitle, systemImage: "checkmark")
                            } else {
                                Label(eng.fullTitle, systemImage: eng.icon)
                            }
                        }
                    }
                    Divider()
                    Button(role: .destructive) {
                        AppHaptics.selection()
                        store.setCoachAIEngine(.disabled)
                        onClose()
                    } label: {
                        Label("Desactivar IA (Modo Sin IA)", systemImage: "eye.slash.fill")
                    }
                    Divider()
                    Button(action: onOpenSettings) {
                        Label(
                            AppDistributionChannel.supportsCloudGemini ? "Configurar API Key y Ajustes" : "Ajustes de Apple Intelligence",
                            systemImage: AppDistributionChannel.supportsCloudGemini ? "key.fill" : "apple.intelligence"
                        )
                    }
                } label: {
                    let engineColor: Color = {
                        switch store.coachAIEngine {
                        case .gemini: return hasKey ? AiRedesignPalette.activeGreen : AiRedesignPalette.textSecondary
                        case .hybrid: return AiRedesignPalette.primaryAccent
                        case .appleIntelligence: return AppleIntelligenceCoachService.isAvailableNow ? AiRedesignPalette.activeGreen : AiRedesignPalette.amberPillFg
                        case .disabled: return AiRedesignPalette.textMuted
                        }
                    }()
                    let engineLabel: String = {
                        if !AppDistributionChannel.supportsCloudGemini {
                            return store.coachAIEngine == .disabled ? "Sin IA" : "Apple Int."
                        }
                        switch store.coachAIEngine {
                        case .gemini: return hasKey ? "Gemini" : "API Key"
                        case .hybrid: return "Híbrido"
                        case .appleIntelligence: return "Apple Int."
                        case .disabled: return "Sin IA"
                        }
                    }()
                    HStack(spacing: 5) {
                        Image(systemName: store.coachAIEngine.icon)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(engineColor)
                        Text(engineLabel)
                            .font(ImprovingFont.caption(12))
                            .fontWeight(.medium)
                            .foregroundColor(AiRedesignPalette.isDark ? engineColor : AiRedesignPalette.textPrimary)
                            .lineLimit(1)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundColor(AiRedesignPalette.textMuted)
                    }
                    .padding(.horizontal, 11)
                    .frame(height: 34)
                    .background(Capsule().fill(AiRedesignPalette.nestedTile))
                    .overlay(Capsule().strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.8))
                }

                Button {
                    AppHaptics.selection()
                    if !speechRecognizer.isRecording {
                        dictationBasePrefix = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                    speechRecognizer.toggleRecording { transcript in
                        if dictationBasePrefix.isEmpty {
                            inputText = transcript
                        } else {
                            inputText = dictationBasePrefix + " " + transcript
                        }
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: speechRecognizer.isRecording ? "waveform.circle.fill" : "mic")
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundColor(speechRecognizer.isRecording ? .white : AiRedesignPalette.primaryAccent)
                        Text(speechRecognizer.isRecording ? "Escuchando…" : "Voz")
                            .font(ImprovingFont.caption(12))
                            .fontWeight(.medium)
                            .foregroundColor(speechRecognizer.isRecording ? .white : AiRedesignPalette.textPrimary)
                    }
                    .padding(.horizontal, 11)
                    .frame(height: 34)
                    .background(Capsule().fill(speechRecognizer.isRecording ? AiRedesignPalette.coralAccent : AiRedesignPalette.nestedTile))
                    .overlay(Capsule().strokeBorder(speechRecognizer.isRecording ? Color.clear : AiRedesignPalette.nestedBorder, lineWidth: 0.8))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dictar por voz")

                Spacer(minLength: 2)

                if store.isCoachThinking {
                    Button {
                        AppHaptics.lightImpact()
                        store.cancelCoachReply()
                    } label: {
                        Image(systemName: "stop.fill")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(.white)
                            .frame(width: 40, height: 40)
                            .background(Circle().fill(AiRedesignPalette.coralAccent))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Detener respuesta")
                } else {
                    let canSend = !inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || pendingJpegData != nil
                    if canSend {
                        Button(action: sendCurrentInput) {
                            Image(systemName: "arrow.up")
                                .font(.system(size: 15.5, weight: .bold))
                                .foregroundColor(AiRedesignPalette.primaryAccentOnSolid)
                                .frame(width: 40, height: 40)
                                .background(
                                    ZStack {
                                        Circle()
                                            .fill(AiRedesignPalette.primaryAccent)
                                            .shadow(color: AiRedesignPalette.primaryAccent.opacity(AiRedesignPalette.isDark ? 0.50 : 0.25), radius: 8, y: 2)
                                        Circle()
                                            .fill(
                                                LinearGradient(
                                                    colors: [Color.white.opacity(0.32), .clear],
                                                    startPoint: .top,
                                                    endPoint: .center
                                                )
                                            )
                                    }
                                )
                                .overlay(Circle().strokeBorder(Color.white.opacity(0.28), lineWidth: 0.8))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Enviar mensaje")
                    } else {
                        Button(action: launchLiveVoiceCall) {
                            Image(systemName: "waveform")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundColor(AiRedesignPalette.primaryAccentOnSolid)
                                .frame(width: 40, height: 40)
                                .background(
                                    ZStack {
                                        Circle()
                                            .fill(AiRedesignPalette.primaryAccent)
                                            .shadow(color: AiRedesignPalette.primaryAccent.opacity(AiRedesignPalette.isDark ? 0.50 : 0.25), radius: 8, y: 2)
                                        Circle()
                                            .fill(
                                                LinearGradient(
                                                    colors: [Color.white.opacity(0.32), .clear],
                                                    startPoint: .top,
                                                    endPoint: .center
                                                )
                                            )
                                    }
                                )
                                .overlay(Circle().strokeBorder(Color.white.opacity(0.28), lineWidth: 0.8))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Iniciar llamada de voz en vivo")
                    }
                }
            }
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 14)
        .background(
            ZStack {
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .shadow(color: AiRedesignPalette.cardShadow, radius: 16, x: 0, y: 6)
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(AiRedesignPalette.isDark ? Color(hex: 0x0D1219, alpha: 0.62) : Color(hex: 0xEBE8E1, alpha: 0.78))
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(AiRedesignPalette.glassTopSheen)
            }
        )
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(AiRedesignPalette.glassRimGradient(), lineWidth: 1.0)
        )
    }

    private func coachErrorBanner(_ errBanner: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 13))
                .foregroundColor(AiRedesignPalette.amberPillFg)
            Text(errBanner)
                .font(ImprovingFont.caption(11.5))
                .foregroundColor(AiRedesignPalette.textSecondary)
                .lineLimit(2)
            Spacer(minLength: 4)
            if let lastUser = store.coachMessages.last(where: { $0.isUser })?.text {
                Button("Reintentar") {
                    store.lastCoachErrorMessage = nil
                    store.sendCoachPrompt(lastUser)
                }
                .font(ImprovingFont.caption(11.5))
                .fontWeight(.bold)
                .foregroundColor(AiRedesignPalette.primaryAccent)
            }
            Button {
                store.lastCoachErrorMessage = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(AiRedesignPalette.textMuted)
                    .frame(width: 28, height: 28)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(AiRedesignPalette.amberPillBg))
    }

    // MARK: - Suggestion Cards (2-Up Compact Rounded Cards)

    private func suggestionCard(index: Int, icon: String, title: String, subtitle: String, action: @escaping () -> Void) -> some View {
        let badgeStyle: (bg: Color, fg: Color) = {
            switch index % 4 {
            case 0: return (AiRedesignPalette.bluePillBg, AiRedesignPalette.bluePillFg)
            case 1: return (AiRedesignPalette.emeraldPillBg, AiRedesignPalette.emeraldPillFg)
            case 2: return (AiRedesignPalette.amberPillBg, AiRedesignPalette.amberPillFg)
            default: return (AiRedesignPalette.coralPillBg, AiRedesignPalette.coralPillFg)
            }
        }()

        return Button(action: action) {
            HStack(alignment: .top, spacing: 11) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(badgeStyle.fg)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(badgeStyle.bg))

                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                    Text(subtitle)
                        .font(ImprovingFont.caption(11.5))
                        .foregroundColor(AiRedesignPalette.textSecondary)
                        .multilineTextAlignment(.leading)
                        .lineLimit(2)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 14)
            .frame(width: 184, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(AiRedesignPalette.card)
                    .shadow(color: AiRedesignPalette.cardShadow, radius: 10, x: 0, y: 3)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(AiRedesignPalette.cardBorder, lineWidth: 0.9)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Message Rows & Tool Action Cards

    @ViewBuilder
    private func coachMessageRow(_ msg: CoachChatMessage) -> some View {
        if msg.isUser {
            userMessageBubble(msg)
        } else if !msg.isStreaming || !msg.text.isEmpty || !msg.appliedActions.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                assistantMessageBubble(msg)
                if !msg.memoryEvents.isEmpty {
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(msg.memoryEvents) { ev in
                            memoryEventPill(ev, messageId: msg.id)
                        }
                    }
                    .padding(.leading, 38)
                }
                if !msg.isStreaming, msg.id == store.coachMessages.last?.id, !msg.followUpChips.isEmpty, !store.isCoachThinking {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 7) {
                            ForEach(msg.followUpChips, id: \.self) { chip in
                                Button {
                                    AppHaptics.selection()
                                    store.sendCoachPrompt(chip)
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: "sparkles")
                                            .font(.system(size: 10, weight: .bold))
                                        Text(chip)
                                            .font(ImprovingFont.caption(11.5))
                                            .fontWeight(.semibold)
                                    }
                                    .foregroundColor(AiRedesignPalette.primaryAccent)
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 7)
                                    .background(Capsule().fill(AiRedesignPalette.bluePillBg))
                                    .overlay(Capsule().strokeBorder(AiRedesignPalette.primaryAccent.opacity(0.24), lineWidth: 0.7))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.leading, 38)
                    }
                }
            }
        }
    }

    private func memoryEventPill(_ ev: CoachMemoryChatEvent, messageId: String) -> some View {
        let catColor = Color(hex: ev.category.accentHex)
        return HStack(spacing: 7) {
            Image(systemName: ev.isUndone ? "brain" : "brain.head.profile")
                .font(.system(size: 11, weight: .bold))
                .foregroundColor(ev.isUndone ? AiRedesignPalette.textMuted : catColor)

            VStack(alignment: .leading, spacing: 1.5) {
                HStack(spacing: 4) {
                    Text(memoryEventVerb(ev))
                        .font(ImprovingFont.caption(10.5))
                        .fontWeight(.bold)
                        .foregroundColor(ev.isUndone ? AiRedesignPalette.textMuted : catColor)
                    if let ttl = ev.ttlDays, ttl > 0, !ev.isUndone {
                        Text("· \(ttl)d")
                            .font(ImprovingFont.caption(10))
                            .fontWeight(.semibold)
                            .foregroundColor(AiRedesignPalette.amberPillFg)
                    }
                }
                Text(ev.summaryText)
                    .font(ImprovingFont.caption(11.5))
                    .foregroundColor(ev.isUndone ? AiRedesignPalette.textMuted : AiRedesignPalette.textSecondary)
                    .strikethrough(ev.isUndone)
                    .lineLimit(2)
            }
            .onTapGesture {
                showMemorySheet = true
            }

            Spacer(minLength: 4)

            if ev.isUndone {
                Text("Olvidado")
                    .font(ImprovingFont.caption(10))
                    .foregroundColor(AiRedesignPalette.textMuted)
            } else if ev.kind == .proposed && !ev.isAccepted {
                Button {
                    AppHaptics.selection()
                    withAnimation(.easeInOut(duration: 0.2)) {
                        store.acceptProposedMemoryChatEvent(messageId: messageId, eventId: ev.id)
                    }
                } label: {
                    let acceptLabel: String = {
                        switch ev.proposedAction {
                        case .resolve: return "Archivar"
                        case .update: return "Actualizar"
                        case .add, .none: return "Guardar"
                        }
                    }()
                    Text(acceptLabel)
                        .font(ImprovingFont.caption(10.5))
                        .fontWeight(.bold)
                        .foregroundColor(AiRedesignPalette.activeGreenOnSolid)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(AiRedesignPalette.activeGreen))
                }
                .buttonStyle(.plain)

                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        store.undoMemoryChatEvent(messageId: messageId, eventId: ev.id)
                    }
                } label: {
                    Text("Ignorar")
                        .font(ImprovingFont.caption(10.5))
                        .foregroundColor(AiRedesignPalette.textMuted)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.plain)
            } else {
                Button {
                    AppHaptics.selection()
                    withAnimation(.easeInOut(duration: 0.2)) {
                        store.undoMemoryChatEvent(messageId: messageId, eventId: ev.id)
                    }
                } label: {
                    Text(ev.kind == .resolved ? "Restaurar" : "Olvidar")
                        .font(ImprovingFont.caption(10.5))
                        .fontWeight(.semibold)
                        .foregroundColor(AiRedesignPalette.textSecondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(AiRedesignPalette.nestedTile))
                        .overlay(Capsule().strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(AiRedesignPalette.card)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder((ev.isUndone ? AiRedesignPalette.cardBorder : catColor.opacity(0.28)), lineWidth: 0.8)
        )
    }

    private func memoryEventVerb(_ ev: CoachMemoryChatEvent) -> String {
        if ev.isUndone { return "Descartado" }
        switch ev.kind {
        case .added: return "Guardado en conciencia · \(ev.category.shortName)"
        case .updated: return "Actualizado en conciencia · \(ev.category.shortName)"
        case .resolved: return "Resuelto · \(ev.category.shortName)"
        case .proposed:
            switch ev.proposedAction {
            case .resolve: return "¿Archivar? · \(ev.category.shortName)"
            case .update: return "¿Actualizar? · \(ev.category.shortName)"
            case .add, .none: return "¿Recordar? · \(ev.category.shortName)"
            }
        }
    }

    private func userMessageBubble(_ msg: CoachChatMessage) -> some View {
        HStack {
            Spacer(minLength: 44)
            VStack(alignment: .trailing, spacing: 6) {
                if let photoName = msg.attachedPhotoFilename, !photoName.isEmpty {
                    AsyncCachedMealPhotoView(filename: photoName, maxPixelSize: 510) {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(AiRedesignPalette.nestedTile)
                    }
                    .frame(width: 170, height: 120)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(AiRedesignPalette.cardBorder, lineWidth: 0.9)
                    )
                }
                Text(msg.text)
                    .font(ImprovingFont.body(14.5))
                    .foregroundColor(AiRedesignPalette.isDark ? Color.white : Color.white)
                    .padding(.horizontal, 15)
                    .padding(.vertical, 11)
                    .background(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .fill(AiRedesignPalette.isDark ? Color(hex: 0x264166) : AiRedesignPalette.primaryAccent)
                    )
                    .contextMenu {
                        Button {
                            UIPasteboard.general.string = msg.text
                        } label: {
                            Label("Copiar mensaje", systemImage: "doc.on.doc")
                        }
                        Button(role: .destructive) {
                            AppHaptics.selection()
                            withAnimation(.easeInOut(duration: 0.2)) {
                                store.deleteCoachMessage(id: msg.id)
                            }
                        } label: {
                            Label("Quitar mensaje", systemImage: "trash")
                        }
                    }
            }
        }
    }

    private func assistantMessageBubble(_ msg: CoachChatMessage) -> some View {
        HStack(alignment: .top, spacing: 10) {
            CoreMascotMiniBadge(size: 28, state: liveCoreState)
                .padding(.top, 4)

            VStack(alignment: .leading, spacing: 9) {
                if let title = msg.verdictTitle, !title.isEmpty {
                    Text(title)
                        .font(ImprovingFont.microLabel(11))
                        .foregroundColor(AiRedesignPalette.activeGreen)
                }

                Text(msg.text)
                    .font(ImprovingFont.body(14.5))
                    .foregroundColor(AiRedesignPalette.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)

                if !msg.appliedActions.isEmpty {
                    VStack(spacing: 7) {
                        ForEach(msg.appliedActions) { act in
                            appliedActionRow(act, messageId: msg.id)
                        }
                    }
                    .padding(.top, 2)
                }

                if !msg.bullets.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(msg.bullets, id: \.self) { b in
                            HStack(alignment: .top, spacing: 7) {
                                Circle()
                                    .fill(AiRedesignPalette.primaryAccent)
                                    .frame(width: 5, height: 5)
                                    .padding(.top, 7)
                                Text(b)
                                    .font(ImprovingFont.caption(13))
                                    .foregroundColor(AiRedesignPalette.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .padding(.top, 2)
                }

                assistantMessageFooter(msg)
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 13)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(AiRedesignPalette.card)
                    .shadow(color: AiRedesignPalette.cardShadow, radius: 8, x: 0, y: 2)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(AiRedesignPalette.cardBorder, lineWidth: 0.9)
            )
            .contextMenu {
                Button {
                    var full = msg.text
                    if !msg.bullets.isEmpty {
                        full += "\n" + msg.bullets.map { "• \($0)" }.joined(separator: "\n")
                    }
                    UIPasteboard.general.string = full
                } label: {
                    Label("Copiar respuesta", systemImage: "doc.on.doc")
                }
                Button(role: .destructive) {
                    if voiceSynth.speakingMessageId == msg.id {
                        voiceSynth.stop()
                    }
                    AppHaptics.selection()
                    withAnimation(.easeInOut(duration: 0.2)) {
                        store.deleteCoachMessage(id: msg.id)
                    }
                } label: {
                    Label("Quitar mensaje", systemImage: "trash")
                }
            }
            Spacer(minLength: 14)
        }
    }

    private func appliedActionRow(_ act: CoachAppliedAction, messageId: String) -> some View {
        let tint: Color = act.isUndone ? AiRedesignPalette.textMuted : Color(hex: act.badgeColorHex)
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: act.isUndone ? "arrow.uturn.backward.circle" : act.icon)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundColor(tint)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(tint.opacity(0.16)))

                VStack(alignment: .leading, spacing: 1.5) {
                    Text(act.isUndone ? "\(act.title) · Deshecho" : act.title)
                        .font(ImprovingFont.caption(12))
                        .fontWeight(.bold)
                        .foregroundColor(act.isUndone ? AiRedesignPalette.textMuted : AiRedesignPalette.textPrimary)
                    Text(act.detail)
                        .font(ImprovingFont.caption(11.5))
                        .foregroundColor(AiRedesignPalette.textSecondary)
                        .lineLimit(2)
                }
                Spacer(minLength: 4)

                if act.undoPayload != nil {
                    if act.isUndone {
                        Text("Deshecho")
                            .font(ImprovingFont.caption(10.5))
                            .fontWeight(.semibold)
                            .foregroundColor(AiRedesignPalette.textMuted)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(AiRedesignPalette.neutralPillBg))
                    } else {
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                store.undoCoachAction(messageId: messageId, actionId: act.id)
                            }
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: "arrow.uturn.backward")
                                    .font(.system(size: 10, weight: .bold))
                                Text("Deshacer")
                                    .font(ImprovingFont.caption(11))
                                    .fontWeight(.bold)
                            }
                            .foregroundColor(AiRedesignPalette.textPrimary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(AiRedesignPalette.card))
                            .overlay(Capsule().strokeBorder(AiRedesignPalette.cardBorder, lineWidth: 0.8))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if let routineId = act.launchedRoutineId, !act.isUndone {
                Button {
                    AppHaptics.selection()
                    store.launchStrengthRoutineById(routineId)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "play.fill")
                            .font(.system(size: 11, weight: .bold))
                        Text("Abrir en Strength Builder")
                            .font(ImprovingFont.caption(12))
                            .fontWeight(.bold)
                    }
                    .foregroundColor(AiRedesignPalette.activeGreenOnSolid)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(AiRedesignPalette.activeGreen))
                }
                .buttonStyle(.plain)
            }

            if let wkId = act.openedWorkoutId, !act.isUndone {
                Button {
                    AppHaptics.selection()
                    store.openWorkoutFromCoach(workoutId: wkId, dateIso: act.openedWorkoutDateIso)
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "figure.strengthtraining.traditional")
                            .font(.system(size: 11, weight: .bold))
                        Text("Ver entreno")
                            .font(ImprovingFont.caption(12))
                            .fontWeight(.bold)
                    }
                    .foregroundColor(AiRedesignPalette.primaryAccentOnSolid)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(AiRedesignPalette.primaryAccent))
                }
                .buttonStyle(.plain)
            }

            if !act.suggestedMeals.isEmpty {
                VStack(spacing: 6) {
                    ForEach(act.suggestedMeals) { opt in
                        HStack(alignment: .center, spacing: 8) {
                            Text(opt.emoji).font(.system(size: 18))
                            VStack(alignment: .leading, spacing: 2) {
                                Text(opt.title)
                                    .font(ImprovingFont.caption(12.5))
                                    .fontWeight(.bold)
                                    .foregroundColor(AiRedesignPalette.textPrimary)
                                if !opt.description.isEmpty {
                                    Text(opt.description)
                                        .font(ImprovingFont.caption(11))
                                        .foregroundColor(AiRedesignPalette.textSecondary)
                                        .lineLimit(2)
                                }
                                Text("\(opt.kcal) kcal · \(opt.proteinG)g P · \(opt.carbsG)g C · \(opt.fatG)g G")
                                    .font(ImprovingFont.caption(11))
                                    .monospacedDigit()
                                    .foregroundColor(AiRedesignPalette.primaryAccent)
                            }
                            Spacer(minLength: 4)
                            Button {
                                store.logSuggestedMealFromCoach(messageId: messageId, actionId: act.id, optionId: opt.id)
                            } label: {
                                Text(opt.isLogged ? "✓ Deshacer" : "+ Registrar")
                                    .font(ImprovingFont.caption(11))
                                    .fontWeight(.bold)
                                    .foregroundColor(opt.isLogged ? AiRedesignPalette.emeraldPillFg : AiRedesignPalette.primaryAccentOnSolid)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(Capsule().fill(opt.isLogged ? AiRedesignPalette.emeraldPillBg : AiRedesignPalette.primaryAccent))
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(9)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(AiRedesignPalette.card))
                    }
                }
            }

            if let sim = act.simulationResult {
                HStack(spacing: 6) {
                    Text(String(format: "VFC %+.1f ms", locale: AppFormatters.esLocale, sim.hrvDeltaMs))
                        .font(ImprovingFont.caption(10.5))
                        .fontWeight(.bold)
                        .foregroundColor(sim.hrvDeltaMs >= 0 ? AiRedesignPalette.activeGreen : AiRedesignPalette.coralAccent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(AiRedesignPalette.card))
                    Text(String(format: "Profundo %+d min", sim.deepSleepDeltaMin))
                        .font(ImprovingFont.caption(10.5))
                        .fontWeight(.bold)
                        .foregroundColor(sim.deepSleepDeltaMin >= 0 ? AiRedesignPalette.activeGreen : AiRedesignPalette.coralAccent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(AiRedesignPalette.card))
                    Text(String(format: "FCR %+.1f ppm", locale: AppFormatters.esLocale, sim.rhrDeltaBpm))
                        .font(ImprovingFont.caption(10.5))
                        .fontWeight(.bold)
                        .foregroundColor(sim.rhrDeltaBpm <= 0 ? AiRedesignPalette.activeGreen : AiRedesignPalette.coralAccent)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(AiRedesignPalette.card))
                }
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(AiRedesignPalette.nestedTile))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(tint.opacity(act.isUndone ? 0.14 : 0.30), lineWidth: 0.8)
        )
    }

    private func assistantMessageFooter(_ msg: CoachChatMessage) -> some View {
        let isCopied = copiedMessageId == msg.id
        let isSpeaking = voiceSynth.speakingMessageId == msg.id
        return HStack(spacing: 7) {
            if let model = msg.modelUsed, !model.isEmpty {
                Text("\(msg.timestampLabel) · \(model)")
                    .font(ImprovingFont.caption(10.5))
                    .foregroundColor(AiRedesignPalette.textMuted)
            } else {
                Text(msg.timestampLabel)
                    .font(ImprovingFont.caption(10.5))
                    .foregroundColor(AiRedesignPalette.textMuted)
            }
            Spacer()
            Button {
                AppHaptics.selection()
                voiceSynth.toggleSpeak(text: msg.text, messageId: msg.id)
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: isSpeaking ? "stop.circle.fill" : "speaker.wave.2.fill")
                        .font(.system(size: 10.5, weight: .semibold))
                    Text(isSpeaking ? "Parar" : "Escuchar")
                        .font(ImprovingFont.caption(10.5))
                        .fontWeight(.semibold)
                }
                .foregroundColor(isSpeaking ? AiRedesignPalette.coralAccent : AiRedesignPalette.primaryAccent)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Capsule().fill(AiRedesignPalette.nestedTile))
            }
            .buttonStyle(.plain)

            Button {
                var full = msg.text
                if !msg.bullets.isEmpty {
                    full += "\n" + msg.bullets.map { "• \($0)" }.joined(separator: "\n")
                }
                UIPasteboard.general.string = full
                AppHaptics.lightImpact()
                withAnimation(.easeInOut(duration: 0.2)) {
                    copiedMessageId = msg.id
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
                    if copiedMessageId == msg.id {
                        withAnimation(.easeOut(duration: 0.2)) {
                            copiedMessageId = nil
                        }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: isCopied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 10.5, weight: .semibold))
                    Text(isCopied ? "Copiado" : "Copiar")
                        .font(ImprovingFont.caption(10.5))
                        .fontWeight(.semibold)
                }
                .foregroundColor(isCopied ? AiRedesignPalette.activeGreen : AiRedesignPalette.textMuted)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Capsule().fill(AiRedesignPalette.nestedTile))
            }
            .buttonStyle(.plain)

            Button {
                if voiceSynth.speakingMessageId == msg.id {
                    voiceSynth.stop()
                }
                AppHaptics.selection()
                withAnimation(.easeInOut(duration: 0.2)) {
                    store.deleteCoachMessage(id: msg.id)
                }
            } label: {
                Image(systemName: "trash")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundColor(AiRedesignPalette.textMuted)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(AiRedesignPalette.nestedTile))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Quitar mensaje")
        }
        .padding(.top, 2)
    }

    // MARK: - Actions

    private func triggerGoalCelebration() {
        justCompletedGoal = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.2) {
            justCompletedGoal = false
        }
    }

    private func launchLiveVoiceCall() {
        isComposerFocused = false
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        if speechRecognizer.isRecording {
            speechRecognizer.stopRecording()
        }
        if voiceSynth.speakingMessageId != nil {
            voiceSynth.stop()
        }
        if store.isCoachThinking {
            store.cancelCoachReply()
        }
        AppHaptics.mediumImpact()
        showLiveVoiceCall = true
    }

    private func sendCurrentInput() {
        let q = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (!q.isEmpty || pendingJpegData != nil), !store.isCoachThinking else { return }
        let jpg = pendingJpegData
        let savedName = jpg.flatMap { MealPhotoStorage.savePhotoData($0) }
        inputText = ""
        pendingImage = nil
        pendingJpegData = nil
        selectedPhotoItem = nil
        store.sendCoachPrompt(q, jpegImageData: jpg, attachedPhotoFilename: savedName)
    }
}

