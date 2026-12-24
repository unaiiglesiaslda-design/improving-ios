import SwiftUI
import PhotosUI
import UIKit
import Speech
import AVFoundation

// MARK: - Ask Improving AI Screen (P6 + Apartado 1.4: Long-Term Memory + Voice Dictation + Threads + Photo Attachments!)

struct AskBevelScreen: View {
    var store: ImprovingStore
    let onClose: () -> Void
    let onOpenSettings: () -> Void

    @State private var inputText: String = ""
    @State private var selectedPhotoItem: PhotosPickerItem? = nil
    @State private var pendingImage: UIImage? = nil
    @State private var pendingJpegData: Data? = nil
    @State private var showHistorySheet: Bool = false
    @State private var showMemorySheet: Bool = false
    @State private var showPersonalityArchiveSheet: Bool = false
    @State private var personalitySheetInitialTab: Int = 0
    @State private var showLiveVoiceCall: Bool = false
    @State private var copiedMessageId: String? = nil
    @State private var dictationBasePrefix: String = ""
    @StateObject private var speechRecognizer = SpeechDictationController()
    @ObservedObject private var voiceSynth = CoachVoiceSynthesizer.shared

    private var hasUserConversation: Bool {
        !store.coachMessages.isEmpty
    }

    var body: some View {
        let userName = store.userProfile.displayFirstName.isEmpty ? "tú" : store.userProfile.displayFirstName
        let hasKey = !store.geminiApiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        ZStack {
            RadialGradient(
                colors: BevelColors.isDarkMode
                    ? [Color(hex: 0x262B3D), Color(hex: 0x16181F), Color(hex: 0x121317)]
                    : [BevelColors.canvas, BevelColors.canvas],
                center: UnitPoint(x: 0.5, y: 0.25),
                startRadius: 20,
                endRadius: 520
            )
            .ignoresSafeArea()

            VStack(spacing: 0) {
                // Top Bar: History + New Chat | Model Status Pill | Close
                HStack(spacing: 8) {
                    Button { showHistorySheet = true } label: {
                        ZStack(alignment: .topTrailing) {
                            Image(systemName: "clock.arrow.circlepath")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundColor(BevelColors.textPrimary)
                                .frame(width: 40, height: 40)
                                .background(Circle().fill(BevelColors.glassChromeFill))
                                .overlay(Circle().strokeBorder(BevelColors.glassChromeBorder, lineWidth: 0.8))
                            if !store.coachThreads.isEmpty {
                                Text("\(min(store.coachThreads.count, 99))")
                                    .font(.system(size: 9, weight: .bold, design: .rounded))
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 4.5)
                                    .padding(.vertical, 1.5)
                                    .background(Capsule().fill(BevelColors.indigoEnd))
                                    .offset(x: 3, y: -3)
                            }
                        }
                    }

                    Button {
                        AppHaptics.selection()
                        store.startNewCleanChat()
                    } label: {
                        Image(systemName: "square.and.pencil")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(BevelColors.textPrimary)
                            .frame(width: 40, height: 40)
                            .background(Circle().fill(BevelColors.glassChromeFill))
                            .overlay(Circle().strokeBorder(BevelColors.glassChromeBorder, lineWidth: 0.8))
                    }

                    Button {
                        showMemorySheet = true
                    } label: {
                        ZStack(alignment: .topTrailing) {
                            Image(systemName: "brain.head.profile")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundColor(BevelColors.skyBlue)
                                .frame(width: 40, height: 40)
                                .background(Circle().fill(BevelColors.glassChromeFill))
                                .overlay(Circle().strokeBorder(BevelColors.glassChromeBorder, lineWidth: 0.8))
                            let activeMemCount = store.activeCoachMemoryCount
                            if activeMemCount > 0 {
                                Text("\(min(activeMemCount, 99))")
                                    .font(.system(size: 9, weight: .bold, design: .rounded))
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 4.5)
                                    .padding(.vertical, 1.5)
                                    .background(Capsule().fill(BevelColors.greenPrimary))
                                    .offset(x: 3, y: -3)
                            }
                        }
                    }
                    .accessibilityLabel("Conciencia del Coach")

                    Spacer(minLength: 4)

                    Button {
                        personalitySheetInitialTab = 0
                        showPersonalityArchiveSheet = true
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: store.coachPersonalityTone.icon)
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(hasKey ? BevelColors.greenPrimary : BevelColors.skyBlue)
                            Text("\(store.coachPersonalityTone.rawValue) · \(store.coachDetailLevel.rawValue)")
                                .font(ImprovingFont.caption(11.5))
                                .fontWeight(.semibold)
                                .foregroundColor(BevelColors.textPrimary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.82)
                        }
                        .padding(.horizontal, 10)
                        .frame(height: 34)
                        .background(Capsule().fill(BevelColors.glassChromeFill))
                        .overlay(Capsule().strokeBorder(BevelColors.glassChromeBorder, lineWidth: 0.8))
                    }

                    Button {
                        personalitySheetInitialTab = 1
                        showPersonalityArchiveSheet = true
                    } label: {
                        Image(systemName: "archivebox")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(BevelColors.textPrimary)
                            .frame(width: 36, height: 36)
                            .background(Circle().fill(BevelColors.glassChromeFill))
                            .overlay(Circle().strokeBorder(BevelColors.glassChromeBorder, lineWidth: 0.8))
                    }
                    .accessibilityLabel("Archivo de insights del Coach")

                    Spacer(minLength: 4)

                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(BevelColors.textPrimary)
                            .frame(width: 40, height: 40)
                            .background(Circle().fill(BevelColors.glassChromeFill))
                            .overlay(Circle().strokeBorder(BevelColors.glassChromeBorder, lineWidth: 0.8))
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)

                if !hasUserConversation {
                    VStack(spacing: 18) {
                        Spacer()
                        BevelMascotOrb(size: 92)
                        VStack(spacing: 6) {
                            Text(store.dateLabel)
                                .font(ImprovingFont.caption(14))
                                .foregroundColor(BevelColors.textSecondary)
                            Text(userName == "tú" ? "Hola, ¿qué necesitas?" : "Hola, \(userName).")
                                .font(ImprovingFont.displayLarge(28))
                                .foregroundColor(BevelColors.textPrimary)
                            Text("Pregúntame lo que sea o pídeme crear, editar o borrar entrenos con series y FC real, registrar comidas o hábitos, o configurar toda la app a tu gusto.")
                                .font(ImprovingFont.body(13.5))
                                .foregroundColor(BevelColors.textSecondary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 34)

                            Button {
                                launchLiveVoiceCall()
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: "waveform")
                                        .font(.system(size: 14, weight: .bold))
                                        .foregroundColor(.white)
                                        .frame(width: 26, height: 26)
                                        .background(
                                            Circle().fill(
                                                LinearGradient(
                                                    colors: [BevelColors.greenPrimary, BevelColors.skyBlue],
                                                    startPoint: .topLeading,
                                                    endPoint: .bottomTrailing
                                                )
                                            )
                                        )
                                    Text("Iniciar llamada de voz")
                                        .font(ImprovingFont.cardTitle(13.5))
                                        .foregroundColor(BevelColors.textPrimary)
                                    Image(systemName: "phone.fill")
                                        .font(.system(size: 11.5, weight: .semibold))
                                        .foregroundColor(BevelColors.greenPrimary)
                                }
                                .padding(.leading, 8)
                                .padding(.trailing, 14)
                                .padding(.vertical, 8)
                                .background(Capsule().fill(BevelColors.glassChromeFill))
                                .overlay(
                                    Capsule().strokeBorder(
                                        LinearGradient(
                                            colors: [BevelColors.greenPrimary.opacity(0.45), BevelColors.skyBlue.opacity(0.35)],
                                            startPoint: .leading,
                                            endPoint: .trailing
                                        ),
                                        lineWidth: 1
                                    )
                                )
                            }
                            .buttonStyle(.plain)
                            .padding(.top, 8)
                            .accessibilityLabel("Iniciar llamada de voz en vivo con Improving IA")
                        }
                        Spacer()
                        Spacer()
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    }
                } else {
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(spacing: 14) {
                                ForEach(store.coachMessages) { msg in
                                    coachMessageRow(msg)
                                        .id(msg.id)
                                }

                                if store.isCoachThinking && (store.coachMessages.last?.text.isEmpty ?? true) {
                                    HStack(spacing: 10) {
                                        BevelMascotOrb(size: 26)
                                        HStack(spacing: 8) {
                                            ProgressView().scaleEffect(0.85)
                                            Text("Analizando tus últimos 30 días y constantes...")
                                                .font(ImprovingFont.caption(12.5))
                                                .foregroundColor(BevelColors.textSecondary)
                                        }
                                        .padding(12)
                                        .background(RoundedRectangle(cornerRadius: 16).fill(BevelColors.card))
                                        Spacer()
                                    }
                                    .id("thinking_indicator")
                                }
                            }
                            .padding(16)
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
                    }
                }

                // Dynamic Data-Aware Suggestion Cards (only evaluated when conversation is empty — NEVER per streamed token/keystroke!)
                if !hasUserConversation {
                    let suggestions = store.dynamicCoachSuggestions
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(suggestions) { item in
                                suggestionCard(icon: item.icon, title: item.title, subtitle: item.subtitle) {
                                    store.sendCoachPrompt(item.prompt)
                                }
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 10)
                    }
                }

                if let errBanner = store.lastCoachErrorMessage {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 13))
                            .foregroundColor(BevelColors.amberStart)
                        Text(errBanner)
                            .font(ImprovingFont.caption(11.5))
                            .foregroundColor(BevelColors.textSecondary)
                            .lineLimit(2)
                        Spacer(minLength: 4)
                        if let lastUser = store.coachMessages.last(where: { $0.isUser })?.text {
                            Button("Reintentar") {
                                store.lastCoachErrorMessage = nil
                                store.sendCoachPrompt(lastUser)
                            }
                            .font(ImprovingFont.caption(11.5))
                            .fontWeight(.bold)
                            .foregroundColor(BevelColors.indigoEnd)
                        }
                        Button {
                            store.lastCoachErrorMessage = nil
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 11, weight: .bold))
                                .foregroundColor(BevelColors.textMuted)
                                .frame(width: 28, height: 28)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 14).fill(BevelColors.amberSoftBg))
                    .padding(.horizontal, 14)
                    .padding(.bottom, 6)
                }

                // Frosted Glass Open-Ended Multimodal Composer Box
                VStack(alignment: .leading, spacing: 10) {
                    if let img = pendingImage {
                        HStack(spacing: 10) {
                            ZStack(alignment: .topTrailing) {
                                Image(uiImage: img)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 62, height: 62)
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
                                    .foregroundColor(BevelColors.textPrimary)
                                Text("Gemini la analizará junto con tus métricas")
                                    .font(ImprovingFont.caption(11))
                                    .foregroundColor(BevelColors.textSecondary)
                            }
                            Spacer()
                        }
                    }

                    TextField("Pregunta a Improving lo que sea", text: $inputText, axis: .vertical)
                        .lineLimit(1...4)
                        .font(ImprovingFont.body(15))
                        .foregroundColor(BevelColors.textPrimary)
                        .onSubmit { sendCurrentInput() }

                    if let voiceErr = speechRecognizer.errorMessage {
                        HStack(spacing: 8) {
                            Image(systemName: "mic.slash.fill")
                                .font(.system(size: 11.5))
                                .foregroundColor(BevelColors.amberStart)
                            Text(voiceErr)
                                .font(ImprovingFont.caption(11.5))
                                .foregroundColor(BevelColors.amberStart)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer()
                            Button("Ajustes") {
                                if let url = URL(string: UIApplication.openSettingsURLString) {
                                    UIApplication.shared.open(url)
                                }
                            }
                            .font(ImprovingFont.caption(11.5))
                            .fontWeight(.bold)
                            .foregroundColor(BevelColors.skyBlue)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 10).fill(BevelColors.amberSoftBg))
                    }

                    if store.coachAIEngine == .appleIntelligence && pendingImage != nil {
                        HStack(spacing: 8) {
                            Image(systemName: "info.circle.fill")
                                .font(.system(size: 12))
                                .foregroundColor(BevelColors.amberStart)
                            Text("Apple Intelligence local solo procesa texto. Usa Híbrido para fotos.")
                                .font(ImprovingFont.caption(11))
                                .foregroundColor(BevelColors.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 4)
                            Button("Usar Híbrido") {
                                AppHaptics.selection()
                                store.setCoachAIEngine(.hybrid)
                            }
                            .font(ImprovingFont.caption(11))
                            .fontWeight(.bold)
                            .foregroundColor(.white)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(BevelColors.skyBlue))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(RoundedRectangle(cornerRadius: 11).fill(BevelColors.amberSoftBg.opacity(0.65)))
                    }

                    HStack(spacing: 8) {
                        PhotosPicker(selection: $selectedPhotoItem, matching: .images, photoLibrary: .shared()) {
                            HStack(spacing: 5) {
                                Image(systemName: "photo.badge.plus")
                                    .font(.system(size: 13, weight: .semibold))
                                Text("Foto")
                                    .font(ImprovingFont.caption(12))
                                    .fontWeight(.semibold)
                            }
                            .foregroundColor(pendingImage != nil ? BevelColors.greenPrimary : BevelColors.textPrimary)
                            .padding(.horizontal, 11)
                            .frame(height: 34)
                            .background(Capsule().fill(Color.white.opacity(0.08)))
                        }

                        Menu {
                            ForEach([CoachAIEngine.gemini, .hybrid, .appleIntelligence]) { eng in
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
                                Label("Configurar API Key y Ajustes", systemImage: "key.fill")
                            }
                        } label: {
                            let engineColor: Color = {
                                switch store.coachAIEngine {
                                case .gemini: return hasKey ? BevelColors.greenPrimary : BevelColors.textSecondary
                                case .hybrid: return BevelColors.skyBlue
                                case .appleIntelligence: return AppleIntelligenceCoachService.isAvailableNow ? BevelColors.greenPrimary : BevelColors.amberStart
                                case .disabled: return BevelColors.textMuted
                                }
                            }()
                            let engineLabel: String = {
                                switch store.coachAIEngine {
                                case .gemini: return hasKey ? "Gemini" : "API Key"
                                case .hybrid: return "Híbrido"
                                case .appleIntelligence: return "Apple Int."
                                case .disabled: return "Sin IA"
                                }
                            }()
                            HStack(spacing: 5) {
                                Image(systemName: store.coachAIEngine.icon).font(.system(size: 11, weight: .semibold))
                                Text(engineLabel)
                                    .font(ImprovingFont.caption(12))
                                    .fontWeight(.semibold)
                                Image(systemName: "chevron.up.chevron.down")
                                    .font(.system(size: 8.5, weight: .bold))
                                    .opacity(0.7)
                            }
                            .foregroundColor(engineColor)
                            .padding(.horizontal, 11)
                            .frame(height: 34)
                            .background(Capsule().fill(Color.white.opacity(0.08)))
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
                                Image(systemName: speechRecognizer.isRecording ? "waveform.circle.fill" : "mic.fill")
                                    .font(.system(size: 12.5, weight: .semibold))
                                Text(speechRecognizer.isRecording ? "Escuchando…" : "Voz")
                                    .font(ImprovingFont.caption(12))
                                    .fontWeight(.semibold)
                            }
                            .foregroundColor(speechRecognizer.isRecording ? .white : BevelColors.skyBlue)
                            .padding(.horizontal, 11)
                            .frame(height: 34)
                            .background(Capsule().fill(speechRecognizer.isRecording ? BevelColors.coralHigh : Color.white.opacity(0.08)))
                        }
                        .accessibilityLabel("Dictar por voz")

                        Spacer()

                        if store.isCoachThinking {
                            Button {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                store.cancelCoachReply()
                            } label: {
                                Image(systemName: "stop.fill")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundColor(.white)
                                    .frame(width: 40, height: 40)
                                    .background(Circle().fill(BevelColors.coralHigh))
                            }
                            .accessibilityLabel("Detener respuesta")
                        } else {
                            let canSend = !inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || pendingJpegData != nil
                            if canSend {
                                Button(action: sendCurrentInput) {
                                    Image(systemName: "arrow.up")
                                        .font(.system(size: 15, weight: .bold))
                                        .foregroundColor(BevelColors.isDarkMode ? .black : .white)
                                        .frame(width: 40, height: 40)
                                        .background(Circle().fill(BevelColors.isDarkMode ? Color.white : BevelColors.floatingDarkButton))
                                }
                                .accessibilityLabel("Enviar mensaje")
                            } else {
                                Button(action: launchLiveVoiceCall) {
                                    Image(systemName: "waveform")
                                        .font(.system(size: 16, weight: .bold))
                                        .foregroundColor(.white)
                                        .frame(width: 40, height: 40)
                                        .background(
                                            Circle().fill(
                                                LinearGradient(
                                                    colors: [BevelColors.greenPrimary, BevelColors.skyBlue, BevelColors.indigoEnd],
                                                    startPoint: .topLeading,
                                                    endPoint: .bottomTrailing
                                                )
                                            )
                                        )
                                        .shadow(color: BevelColors.skyBlue.opacity(0.35), radius: 8, y: 2)
                                }
                                .accessibilityLabel("Iniciar llamada de voz en vivo")
                            }
                        }
                    }
                }
                .padding(14)
                .background(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .fill(BevelColors.glassChromeFill)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 24, style: .continuous)
                        .strokeBorder(BevelColors.glassChromeBorder, lineWidth: 0.9)
                )
                .padding(.horizontal, 14)
                .padding(.bottom, 10)
            }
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
        .sheet(isPresented: $showHistorySheet) {
            CoachChatHistorySheet(
                store: store,
                onSelect: { id in
                    store.selectCoachThread(id)
                    showHistorySheet = false
                },
                onNewChat: {
                    store.startNewCleanChat()
                    showHistorySheet = false
                },
                onClose: { showHistorySheet = false }
            )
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
        .onDisappear {
            if speechRecognizer.isRecording {
                speechRecognizer.stopRecording()
            }
            if voiceSynth.speakingMessageId != nil {
                voiceSynth.stop()
            }
        }
    }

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
                                    .foregroundColor(BevelColors.skyBlue)
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 7)
                                    .background(Capsule().fill(BevelColors.skySoftBg))
                                    .overlay(Capsule().strokeBorder(BevelColors.skyBlue.opacity(0.28), lineWidth: 0.7))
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
                .foregroundColor(ev.isUndone ? BevelColors.textMuted : catColor)

            VStack(alignment: .leading, spacing: 1.5) {
                HStack(spacing: 4) {
                    Text(memoryEventVerb(ev))
                        .font(ImprovingFont.caption(10.5))
                        .fontWeight(.bold)
                        .foregroundColor(ev.isUndone ? BevelColors.textMuted : catColor)
                    if let ttl = ev.ttlDays, ttl > 0, !ev.isUndone {
                        Text("· \(ttl)d")
                            .font(ImprovingFont.caption(10))
                            .fontWeight(.semibold)
                            .foregroundColor(BevelColors.amberStart)
                    }
                }
                Text(ev.summaryText)
                    .font(ImprovingFont.caption(11.5))
                    .foregroundColor(ev.isUndone ? BevelColors.textMuted : BevelColors.textSecondary)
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
                    .foregroundColor(BevelColors.textMuted)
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
                        .foregroundColor(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(BevelColors.greenPrimary))
                }
                .buttonStyle(.plain)

                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        store.undoMemoryChatEvent(messageId: messageId, eventId: ev.id)
                    }
                } label: {
                    Text("Ignorar")
                        .font(ImprovingFont.caption(10.5))
                        .foregroundColor(BevelColors.textMuted)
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
                        .foregroundColor(BevelColors.textSecondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(BevelColors.cardSubtle))
                        .overlay(Capsule().strokeBorder(BevelColors.cardBorder, lineWidth: 0.6))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(BevelColors.cardSubtle.opacity(0.85))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder((ev.isUndone ? BevelColors.cardBorder : catColor.opacity(0.28)), lineWidth: 0.7)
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
                            .fill(BevelColors.cardSubtle)
                    }
                    .frame(width: 170, height: 120)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.8)
                    )
                }
                Text(msg.text)
                    .font(ImprovingFont.body(14.5))
                    .foregroundColor(.white)
                    .padding(.horizontal, 15)
                    .padding(.vertical, 11)
                    .background(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(BevelColors.indigoEnd)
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
            BevelMascotOrb(size: 28)
                .padding(.top, 4)

            VStack(alignment: .leading, spacing: 9) {
                if let title = msg.verdictTitle, !title.isEmpty {
                    Text(title)
                        .font(ImprovingFont.microLabel(11))
                        .foregroundColor(BevelColors.greenPrimary)
                }

                Text(msg.text)
                    .font(ImprovingFont.body(14.5))
                    .foregroundColor(BevelColors.textPrimary)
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
                                    .fill(BevelColors.periwinkleStart)
                                    .frame(width: 5, height: 5)
                                    .padding(.top, 7)
                                Text(b)
                                    .font(ImprovingFont.caption(13))
                                    .foregroundColor(BevelColors.textSecondary)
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
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(BevelColors.card)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(BevelColors.cardBorder, lineWidth: 0.8)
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
            Spacer(minLength: 16)
        }
    }

    private func appliedActionRow(_ act: CoachAppliedAction, messageId: String) -> some View {
        let tint: Color = act.isUndone ? BevelColors.textMuted : Color(hex: act.badgeColorHex)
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
                        .foregroundColor(act.isUndone ? BevelColors.textMuted : BevelColors.textPrimary)
                    Text(act.detail)
                        .font(ImprovingFont.caption(11.5))
                        .foregroundColor(BevelColors.textSecondary)
                        .lineLimit(2)
                }
                Spacer(minLength: 4)

                if act.undoPayload != nil {
                    if act.isUndone {
                        Text("Deshecho")
                            .font(ImprovingFont.caption(10.5))
                            .fontWeight(.semibold)
                            .foregroundColor(BevelColors.textMuted)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(Color.white.opacity(0.05)))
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
                            .foregroundColor(BevelColors.textPrimary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(Color.white.opacity(0.10)))
                            .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 0.7))
                        }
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
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(BevelColors.emeraldEnd))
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
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(BevelColors.indigoEnd))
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
                                    .foregroundColor(BevelColors.textPrimary)
                                if !opt.description.isEmpty {
                                    Text(opt.description)
                                        .font(ImprovingFont.caption(11))
                                        .foregroundColor(BevelColors.textSecondary)
                                        .lineLimit(2)
                                }
                                Text("\(opt.kcal) kcal · \(opt.proteinG)g P · \(opt.carbsG)g C · \(opt.fatG)g G")
                                    .font(ImprovingFont.caption(11))
                                    .monospacedDigit()
                                    .foregroundColor(BevelColors.skyBlue)
                            }
                            Spacer(minLength: 4)
                            Button {
                                store.logSuggestedMealFromCoach(messageId: messageId, actionId: act.id, optionId: opt.id)
                            } label: {
                                Text(opt.isLogged ? "✓ Deshacer" : "+ Registrar")
                                    .font(ImprovingFont.caption(11))
                                    .fontWeight(.bold)
                                    .foregroundColor(opt.isLogged ? BevelColors.greenPrimary : .white)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(Capsule().fill(opt.isLogged ? BevelColors.greenSoftBg : BevelColors.indigoEnd))
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(9)
                        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(BevelColors.card))
                    }
                }
            }

            if let sim = act.simulationResult {
                HStack(spacing: 6) {
                    Text(String(format: "VFC %+.1f ms", locale: Locale(identifier: "es_ES"), sim.hrvDeltaMs))
                        .font(ImprovingFont.caption(10.5))
                        .fontWeight(.bold)
                        .foregroundColor(sim.hrvDeltaMs >= 0 ? BevelColors.greenPrimary : BevelColors.coralHigh)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(BevelColors.card))
                    Text(String(format: "Profundo %+d min", sim.deepSleepDeltaMin))
                        .font(ImprovingFont.caption(10.5))
                        .fontWeight(.bold)
                        .foregroundColor(sim.deepSleepDeltaMin >= 0 ? BevelColors.greenPrimary : BevelColors.coralHigh)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(BevelColors.card))
                    Text(String(format: "FCR %+.1f ppm", locale: Locale(identifier: "es_ES"), sim.rhrDeltaBpm))
                        .font(ImprovingFont.caption(10.5))
                        .fontWeight(.bold)
                        .foregroundColor(sim.rhrDeltaBpm <= 0 ? BevelColors.greenPrimary : BevelColors.coralHigh)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(BevelColors.card))
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(BevelColors.cardSubtle))
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(tint.opacity(act.isUndone ? 0.14 : 0.32), lineWidth: 0.8)
        )
    }

    private func assistantMessageFooter(_ msg: CoachChatMessage) -> some View {
        let isCopied = copiedMessageId == msg.id
        let isSpeaking = voiceSynth.speakingMessageId == msg.id
        return HStack(spacing: 8) {
            if let model = msg.modelUsed, !model.isEmpty {
                Text("\(msg.timestampLabel) · \(model)")
                    .font(ImprovingFont.caption(10.5))
                    .foregroundColor(BevelColors.textMuted)
            } else {
                Text(msg.timestampLabel)
                    .font(ImprovingFont.caption(10.5))
                    .foregroundColor(BevelColors.textMuted)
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
                .foregroundColor(isSpeaking ? BevelColors.coralHigh : BevelColors.skyBlue)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Capsule().fill(Color.white.opacity(0.06)))
            }
            .buttonStyle(.plain)
            Button {
                var full = msg.text
                if !msg.bullets.isEmpty {
                    full += "\n" + msg.bullets.map { "• \($0)" }.joined(separator: "\n")
                }
                UIPasteboard.general.string = full
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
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
                .foregroundColor(isCopied ? BevelColors.greenPrimary : BevelColors.textMuted)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Capsule().fill(Color.white.opacity(0.06)))
            }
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
                    .foregroundColor(BevelColors.textMuted)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(Color.white.opacity(0.06)))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Quitar mensaje")
        }
        .padding(.top, 2)
    }

    private func launchLiveVoiceCall() {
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

    private func suggestionCard(icon: String, title: String, subtitle: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 18))
                    .foregroundColor(BevelColors.skyBlue)
                    .frame(width: 38, height: 38)
                    .background(RoundedRectangle(cornerRadius: 10).fill(BevelColors.cardSubtle))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(ImprovingFont.cardTitle(13.5)).foregroundColor(BevelColors.textPrimary)
                    Text(subtitle).font(ImprovingFont.caption(12)).foregroundColor(BevelColors.textSecondary)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(RoundedRectangle(cornerRadius: 18).fill(BevelColors.glassChromeFill))
            .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(BevelColors.glassChromeBorder, lineWidth: 0.8))
        }
    }
}

private struct CoachChatHistorySheet: View {
    var store: ImprovingStore
    let onSelect: (String) -> Void
    let onNewChat: () -> Void
    let onClose: () -> Void
    @State private var pendingDeleteThread: CoachChatThread? = nil

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Button(action: onNewChat) {
                        HStack(spacing: 8) {
                            Image(systemName: "plus.bubble.fill")
                            Text("Nueva conversación")
                                .font(ImprovingFont.cardTitle(14.5))
                        }
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(Capsule().fill(BevelColors.indigoEnd))
                    }

                    if store.coachThreads.isEmpty {
                        BevelCard(cornerRadius: 18) {
                            Text("Tus conversaciones con el Coach IA se guardarán automáticamente aquí para que puedas retomarlas cuando quieras.")
                                .font(ImprovingFont.body(13.5))
                                .foregroundColor(BevelColors.textSecondary)
                                .padding(16)
                        }
                    } else {
                        ForEach(store.coachThreads) { thread in
                            let isActive = store.activeCoachThreadId == thread.id
                            BevelCard(cornerRadius: 18) {
                                HStack(spacing: 12) {
                                    Button { onSelect(thread.id) } label: {
                                        VStack(alignment: .leading, spacing: 4) {
                                            HStack(spacing: 6) {
                                                if isActive {
                                                    Circle().fill(BevelColors.greenPrimary).frame(width: 7, height: 7)
                                                }
                                                Text(thread.title)
                                                    .font(ImprovingFont.cardTitle(14.5))
                                                    .foregroundColor(BevelColors.textPrimary)
                                                    .lineLimit(1)
                                            }
                                            Text("\(thread.dateIso) · \(thread.updatedAtLabel) · \(thread.messages.count) mensajes")
                                                .font(ImprovingFont.caption(12))
                                                .foregroundColor(BevelColors.textSecondary)
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    }
                                    .buttonStyle(.plain)

                                    Button {
                                        pendingDeleteThread = thread
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(.system(size: 13.5))
                                            .foregroundColor(BevelColors.textMuted)
                                            .frame(width: 44, height: 44)
                                    }
                                    .accessibilityLabel("Eliminar conversación")
                                }
                                .padding(14)
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(BevelColors.canvas)
            .navigationTitle("Historial Coach IA")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cerrar", action: onClose)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .confirmationDialog(
            "¿Eliminar esta conversación?",
            isPresented: Binding(
                get: { pendingDeleteThread != nil },
                set: { if !$0 { pendingDeleteThread = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Eliminar conversación", role: .destructive) {
                if let t = pendingDeleteThread {
                    store.deleteCoachThread(t.id)
                }
                pendingDeleteThread = nil
            }
            Button("Cancelar", role: .cancel) { pendingDeleteThread = nil }
        } message: {
            Text("Se eliminará permanentemente «\(pendingDeleteThread?.title ?? "")».")
        }
    }
}

// MARK: - Long-Term Coach Memory Sheet & Native iOS Speech Dictation Controller (Apartado 1.4)

struct CoachLongTermMemorySheet: View {
    var store: ImprovingStore
    let onClose: () -> Void

    @State private var draftNote: String = ""
    @State private var draftCategory: CoachMemoryCategory = .goals
    @State private var draftIsTemporal: Bool = false
    @State private var draftTtlDays: Int = 7
    @State private var selectedFilter: CoachMemoryCategory? = nil
    @State private var searchQuery: String = ""
    @State private var showArchived: Bool = false
    @State private var editingMemory: CoachMemoryRecord? = nil
    @State private var editContent: String = ""
    @State private var editCategory: CoachMemoryCategory = .lifestyle
    @State private var editImportance: CoachMemoryImportance = .normal

    private let quickTemplates: [(String, CoachMemoryCategory)] = [
        ("Entreno fuerza 4 días/semana por la mañana", .training),
        ("Objetivo: bajar grasa manteniendo masa muscular", .goals),
        ("Molestia ocasional en hombro derecho al hacer press", .healthInjury),
        ("Evito lactosa y cenas después de las 21:00", .nutrition),
        ("Priorizo ≥150 min/semana de Zona 2 y longevidad", .goals)
    ]

    private var filteredActiveMemories: [CoachMemoryRecord] {
        let base = store.activeCoachMemories
        let byCat = selectedFilter == nil ? base : base.filter { $0.category == selectedFilter }
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return byCat }
        return byCat.filter {
            $0.content.lowercased().contains(q) || $0.category.displayName.lowercased().contains(q)
        }
    }

    var body: some View {
        let activeAll = store.activeCoachMemories
        let archivedAll = store.archivedCoachMemories
        let recentEpisodes = CoachConsciousnessEngine.recentValidEpisodes(store.coachEpisodes, maxCount: 6)

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    // 1. Automatic Consciousness Mode Selector
                    BevelCard(cornerRadius: 18) {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 8) {
                                Image(systemName: "brain.head.profile")
                                    .foregroundColor(BevelColors.skyBlue)
                                Text("CONCIENCIA AUTOMÁTICA DEL COACH")
                                    .font(ImprovingFont.microLabel(10))
                                    .foregroundColor(BevelColors.textMuted)
                                Spacer()
                                Text("\(activeAll.count)/\(CoachConsciousnessEngine.maxActiveMemories)")
                                    .font(ImprovingFont.caption(11))
                                    .monospacedDigit()
                                    .foregroundColor(BevelColors.textMuted)
                            }

                            Picker("Modo de memoria", selection: Binding(
                                get: { store.coachAutoMemoryMode },
                                set: { store.setCoachAutoMemoryMode($0) }
                            )) {
                                ForEach(CoachAutoMemoryMode.allCases) { mode in
                                    Text(mode.displayName).tag(mode)
                                }
                            }
                            .pickerStyle(.segmented)

                            Text(store.coachAutoMemoryMode.subtitle)
                                .font(ImprovingFont.caption(12))
                                .foregroundColor(BevelColors.textSecondary)
                        }
                        .padding(14)
                    }

                    // 2. Manual Add Card with Category & Optional Expiration
                    BevelCard(cornerRadius: 18) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("AÑADIR RECUERDO MANUALMENTE")
                                .font(ImprovingFont.microLabel(10))
                                .foregroundColor(BevelColors.textMuted)

                            HStack(spacing: 8) {
                                TextField("Ej. Preparo media maratón en noviembre…", text: $draftNote)
                                    .font(ImprovingFont.body(13.5))
                                    .foregroundColor(BevelColors.textPrimary)
                                    .padding(10)
                                    .background(RoundedRectangle(cornerRadius: 10).fill(BevelColors.cardSubtle))
                                Button {
                                    let cat: CoachMemoryCategory = draftIsTemporal ? .temporaryContext : draftCategory
                                    _ = store.addStructuredCoachMemory(
                                        content: draftNote,
                                        category: cat,
                                        importance: (cat == .healthInjury || cat == .goals) ? .high : .normal,
                                        origin: .userManual,
                                        ttlDays: draftIsTemporal ? draftTtlDays : nil
                                    )
                                    draftNote = ""
                                    AppHaptics.selection()
                                } label: {
                                    Text("Añadir")
                                        .font(ImprovingFont.caption(12.5))
                                        .fontWeight(.bold)
                                        .foregroundColor(.white)
                                        .padding(.horizontal, 13)
                                        .padding(.vertical, 10)
                                        .background(RoundedRectangle(cornerRadius: 10).fill(BevelColors.indigoEnd))
                                }
                                .disabled(draftNote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            }

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    ForEach(CoachMemoryCategory.allCases.filter { $0 != .temporaryContext }) { cat in
                                        let isSel = !draftIsTemporal && draftCategory == cat
                                        Button {
                                            draftIsTemporal = false
                                            draftCategory = cat
                                            AppHaptics.selection()
                                        } label: {
                                            HStack(spacing: 4) {
                                                Image(systemName: cat.icon).font(.system(size: 10))
                                                Text(cat.shortName).font(ImprovingFont.caption(11)).fontWeight(.semibold)
                                            }
                                            .foregroundColor(isSel ? .white : BevelColors.textSecondary)
                                            .padding(.horizontal, 9)
                                            .padding(.vertical, 5)
                                            .background(Capsule().fill(isSel ? Color(hex: cat.accentHex) : BevelColors.cardSubtle))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                    Button {
                                        draftIsTemporal.toggle()
                                        AppHaptics.selection()
                                    } label: {
                                        HStack(spacing: 4) {
                                            Image(systemName: "hourglass").font(.system(size: 10))
                                            Text(draftIsTemporal ? "Temporal (\(draftTtlDays)d)" : "Temporal")
                                                .font(ImprovingFont.caption(11))
                                                .fontWeight(.semibold)
                                        }
                                        .foregroundColor(draftIsTemporal ? .white : BevelColors.amberStart)
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 5)
                                        .background(Capsule().fill(draftIsTemporal ? BevelColors.amberStart : BevelColors.cardSubtle))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }

                            if draftIsTemporal {
                                HStack(spacing: 8) {
                                    Text("Caduca automáticamente en:")
                                        .font(ImprovingFont.caption(11.5))
                                        .foregroundColor(BevelColors.textSecondary)
                                    Spacer()
                                    ForEach([3, 7, 14, 30], id: \.self) { d in
                                        Button {
                                            draftTtlDays = d
                                        } label: {
                                            Text("\(d)d")
                                                .font(ImprovingFont.caption(11))
                                                .fontWeight(.bold)
                                                .foregroundColor(draftTtlDays == d ? .white : BevelColors.textPrimary)
                                                .padding(.horizontal, 8)
                                                .padding(.vertical, 4)
                                                .background(Capsule().fill(draftTtlDays == d ? BevelColors.amberStart : BevelColors.cardSubtle))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                        }
                        .padding(14)
                    }

                    // 3. Search & Category Filter Chips
                    if !activeAll.isEmpty {
                        HStack(spacing: 8) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 12))
                                .foregroundColor(BevelColors.textMuted)
                            TextField("Buscar en la conciencia…", text: $searchQuery)
                                .font(ImprovingFont.caption(13))
                                .foregroundColor(BevelColors.textPrimary)
                            if !searchQuery.isEmpty {
                                Button { searchQuery = "" } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 13))
                                        .foregroundColor(BevelColors.textMuted)
                                }
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(RoundedRectangle(cornerRadius: 12).fill(BevelColors.card))
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(BevelColors.cardBorder, lineWidth: 0.6))

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                filterChip(title: "Todos (\(activeAll.count))", isSelected: selectedFilter == nil, tint: BevelColors.skyBlue) {
                                    selectedFilter = nil
                                }
                                ForEach(CoachMemoryCategory.allCases) { cat in
                                    let cnt = activeAll.filter { $0.category == cat }.count
                                    if cnt > 0 {
                                        filterChip(
                                            title: "\(cat.shortName) (\(cnt))",
                                            isSelected: selectedFilter == cat,
                                            tint: Color(hex: cat.accentHex)
                                        ) {
                                            selectedFilter = (selectedFilter == cat) ? nil : cat
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // 4. Active Memories List
                    Text("Recuerdos activos (\(filteredActiveMemories.count))")
                        .font(ImprovingFont.sectionTitle(16))
                        .foregroundColor(BevelColors.textPrimary)
                        .padding(.top, 2)

                    if filteredActiveMemories.isEmpty {
                        BevelCard(cornerRadius: 16) {
                            Text(activeAll.isEmpty
                                 ? "Aún no hay recuerdos guardados. Habla con el Coach con normalidad: guardará automáticamente lesiones, objetivos, alergias o situaciones temporales relevantes."
                                 : "Ningún recuerdo coincide con este filtro.")
                                .font(ImprovingFont.caption(12.5))
                                .foregroundColor(BevelColors.textSecondary)
                                .padding(14)
                        }
                    } else {
                        ForEach(filteredActiveMemories) { mem in
                            memoryRecordCard(mem)
                        }
                    }

                    // 5. Quick Templates (only when few memories exist)
                    if activeAll.count < 5 {
                        Text("Sugerencias rápidas")
                            .font(ImprovingFont.caption(12))
                            .foregroundColor(BevelColors.textMuted)
                            .padding(.top, 4)

                        ForEach(quickTemplates, id: \.0) { tpl, cat in
                            if !activeAll.contains(where: { CoachConsciousnessEngine.normalizeText($0.content) == CoachConsciousnessEngine.normalizeText(tpl) }) {
                                Button {
                                    _ = store.addStructuredCoachMemory(content: tpl, category: cat, importance: .high, origin: .userManual)
                                    AppHaptics.selection()
                                } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: "plus.circle.fill")
                                            .foregroundColor(Color(hex: cat.accentHex))
                                        Text(tpl)
                                            .font(ImprovingFont.caption(12.5))
                                            .foregroundColor(BevelColors.textPrimary)
                                            .multilineTextAlignment(.leading)
                                        Spacer()
                                    }
                                    .padding(11)
                                    .background(RoundedRectangle(cornerRadius: 12).fill(BevelColors.card))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    // 6. Recent Episodic Continuity (Last Conversations)
                    if !recentEpisodes.isEmpty {
                        Text("Continuidad reciente (\(recentEpisodes.count))")
                            .font(ImprovingFont.sectionTitle(15))
                            .foregroundColor(BevelColors.textPrimary)
                            .padding(.top, 6)

                        ForEach(recentEpisodes) { ep in
                            BevelCard(cornerRadius: 14) {
                                HStack(alignment: .top, spacing: 10) {
                                    Image(systemName: "clock.arrow.circlepath")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundColor(BevelColors.skyBlue)
                                        .padding(.top, 2)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(ep.dateIso)
                                            .font(ImprovingFont.caption(10.5))
                                            .foregroundColor(BevelColors.textMuted)
                                        Text(ep.summary)
                                            .font(ImprovingFont.caption(12.5))
                                            .foregroundColor(BevelColors.textPrimary)
                                    }
                                    Spacer(minLength: 4)
                                    Button {
                                        store.deleteCoachEpisode(id: ep.id)
                                    } label: {
                                        Image(systemName: "xmark")
                                            .font(.system(size: 11, weight: .bold))
                                            .foregroundColor(BevelColors.textMuted)
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(12)
                            }
                        }
                    }

                    // 7. Archived & Expired History (Collapsible)
                    if !archivedAll.isEmpty {
                        DisclosureGroup(isExpanded: $showArchived) {
                            VStack(spacing: 8) {
                                ForEach(archivedAll) { mem in
                                    BevelCard(cornerRadius: 14) {
                                        HStack(alignment: .top, spacing: 10) {
                                            VStack(alignment: .leading, spacing: 4) {
                                                Text(mem.content)
                                                    .font(ImprovingFont.caption(12.5))
                                                    .foregroundColor(BevelColors.textSecondary)
                                                Text(mem.archivedReason ?? (mem.isExpired() ? "Caducado automáticamente" : "Archivado"))
                                                    .font(ImprovingFont.caption(10.5))
                                                    .foregroundColor(BevelColors.textMuted)
                                            }
                                            Spacer(minLength: 6)
                                            Button {
                                                store.restoreCoachMemory(id: mem.id)
                                                AppHaptics.selection()
                                            } label: {
                                                Text("Restaurar")
                                                    .font(ImprovingFont.caption(11))
                                                    .fontWeight(.semibold)
                                                    .foregroundColor(BevelColors.skyBlue)
                                            }
                                            .buttonStyle(.plain)
                                            Button {
                                                store.deleteCoachMemoryPermanently(id: mem.id)
                                            } label: {
                                                Image(systemName: "trash")
                                                    .font(.system(size: 12))
                                                    .foregroundColor(BevelColors.coralHigh)
                                            }
                                            .buttonStyle(.plain)
                                        }
                                        .padding(12)
                                    }
                                }
                            }
                            .padding(.top, 6)
                        } label: {
                            Text("Archivados y caducados (\(archivedAll.count))")
                                .font(ImprovingFont.caption(12.5))
                                .fontWeight(.semibold)
                                .foregroundColor(BevelColors.textMuted)
                        }
                        .padding(.top, 4)
                    }
                }
                .padding(16)
            }
            .background(BevelColors.canvas)
            .navigationTitle("Conciencia del Coach")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cerrar", action: onClose)
                }
            }
            .sheet(item: $editingMemory) { target in
                NavigationStack {
                    Form {
                        Section("Recuerdo") {
                            TextField("Contenido", text: $editContent, axis: .vertical)
                                .lineLimit(2...5)
                        }
                        Section("Categoría e importancia") {
                            Picker("Categoría", selection: $editCategory) {
                                ForEach(CoachMemoryCategory.allCases) { cat in
                                    Label(cat.displayName, systemImage: cat.icon).tag(cat)
                                }
                            }
                            Picker("Importancia", selection: $editImportance) {
                                Text("Crítica").tag(CoachMemoryImportance.critical)
                                Text("Alta").tag(CoachMemoryImportance.high)
                                Text("Normal").tag(CoachMemoryImportance.normal)
                            }
                        }
                    }
                    .navigationTitle("Editar recuerdo")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button("Cancelar") { editingMemory = nil }
                        }
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("Guardar") {
                                store.updateCoachMemory(
                                    id: target.id,
                                    content: editContent,
                                    category: editCategory,
                                    importance: editImportance,
                                    makePermanent: editCategory != .temporaryContext
                                )
                                editingMemory = nil
                            }
                            .fontWeight(.bold)
                            .disabled(editContent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                }
                .presentationDetents([.medium])
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func filterChip(title: String, isSelected: Bool, tint: Color, action: @escaping () -> Void) -> some View {
        Button {
            AppHaptics.selection()
            action()
        } label: {
            Text(title)
                .font(ImprovingFont.caption(11.5))
                .fontWeight(.semibold)
                .foregroundColor(isSelected ? .white : BevelColors.textSecondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Capsule().fill(isSelected ? tint : BevelColors.card))
                .overlay(Capsule().strokeBorder(isSelected ? tint : BevelColors.cardBorder, lineWidth: 0.6))
        }
        .buttonStyle(.plain)
    }

    private func memoryRecordCard(_ mem: CoachMemoryRecord) -> some View {
        let catColor = Color(hex: mem.category.accentHex)
        let daysLeft = mem.daysRemaining()
        return BevelCard(cornerRadius: 16) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center, spacing: 6) {
                    HStack(spacing: 4) {
                        Image(systemName: mem.category.icon)
                            .font(.system(size: 10, weight: .bold))
                        Text(mem.category.shortName)
                            .font(ImprovingFont.caption(10.5))
                            .fontWeight(.bold)
                    }
                    .foregroundColor(catColor)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(catColor.opacity(0.14)))

                    Text(mem.origin.badgeText)
                        .font(ImprovingFont.caption(10))
                        .foregroundColor(BevelColors.textMuted)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2.5)
                        .background(Capsule().fill(BevelColors.cardSubtle))

                    if let days = daysLeft {
                        HStack(spacing: 3) {
                            Image(systemName: "hourglass")
                                .font(.system(size: 9))
                            Text("Caduca en \(days)d")
                                .font(ImprovingFont.caption(10))
                                .fontWeight(.semibold)
                        }
                        .foregroundColor(BevelColors.amberStart)
                    }

                    Spacer()

                    Button {
                        AppHaptics.selection()
                        store.togglePinCoachMemory(id: mem.id)
                    } label: {
                        Image(systemName: mem.isPinned ? "pin.fill" : "pin")
                            .font(.system(size: 12))
                            .foregroundColor(mem.isPinned ? BevelColors.amberStart : BevelColors.textMuted)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(mem.isPinned ? "Desfijar recuerdo" : "Fijar recuerdo")

                    Button {
                        editContent = mem.content
                        editCategory = mem.category
                        editImportance = mem.importance
                        editingMemory = mem
                    } label: {
                        Image(systemName: "pencil")
                            .font(.system(size: 12))
                            .foregroundColor(BevelColors.textMuted)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Editar recuerdo")

                    Button {
                        AppHaptics.selection()
                        store.archiveCoachMemory(id: mem.id)
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 12))
                            .foregroundColor(BevelColors.coralHigh)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Archivar recuerdo")
                }

                Text(mem.content)
                    .font(ImprovingFont.body(13.5))
                    .foregroundColor(BevelColors.textPrimary)

                if daysLeft != nil {
                    Button {
                        AppHaptics.selection()
                        store.makeCoachMemoryPermanent(id: mem.id)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "infinity")
                                .font(.system(size: 10, weight: .bold))
                            Text("Hacer permanente")
                                .font(ImprovingFont.caption(11))
                                .fontWeight(.semibold)
                        }
                        .foregroundColor(BevelColors.skyBlue)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(13)
        }
    }
}

final class SpeechDictationController: ObservableObject {
    @Published var isRecording: Bool = false
    @Published var errorMessage: String? = nil
    private lazy var audioEngine = AVAudioEngine()
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private lazy var speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: "es-ES"))

    func toggleRecording(onTranscript: @escaping (String) -> Void) {
        if isRecording {
            stopRecording()
            return
        }
        errorMessage = nil
        SFSpeechRecognizer.requestAuthorization { [weak self] status in
            DispatchQueue.main.async {
                guard let self else { return }
                switch status {
                case .authorized:
                    Task {
                        let granted = await AVAudioApplication.requestRecordPermission()
                        await MainActor.run {
                            if granted {
                                self.startSession(onTranscript: onTranscript)
                            } else {
                                self.errorMessage = "Permiso de micrófono desactivado. Actívalo en Ajustes."
                            }
                        }
                    }
                case .denied, .restricted:
                    self.errorMessage = "Reconocimiento de voz denegado. Actívalo en Ajustes."
                case .notDetermined:
                    self.errorMessage = "No se pudo verificar el permiso de dictado."
                @unknown default:
                    self.errorMessage = "Dictado por voz no disponible."
                }
            }
        }
    }

    private func startSession(onTranscript: @escaping (String) -> Void) {
        stopRecording()
        guard let recognizer = speechRecognizer, recognizer.isAvailable else {
            errorMessage = "El reconocimiento de voz en español no está disponible ahora mismo."
            return
        }
        let session = AVAudioSession.sharedInstance()
        guard (try? session.setCategory(.record, mode: .measurement, options: .duckOthers)) != nil,
              (try? session.setActive(true, options: .notifyOthersOnDeactivation)) != nil else {
            errorMessage = "No se pudo iniciar el micrófono."
            return
        }
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        self.recognitionRequest = req

        let inputNode = audioEngine.inputNode
        let hwFormat = inputNode.outputFormat(forBus: 0)
        let tapFormat: AVAudioFormat? = (hwFormat.sampleRate > 0 && hwFormat.channelCount > 0) ? hwFormat : nil
        inputNode.removeTap(onBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: tapFormat) { buffer, _ in
            req.append(buffer)
        }
        audioEngine.prepare()
        guard (try? audioEngine.start()) != nil else {
            inputNode.removeTap(onBus: 0)
            errorMessage = "No se pudo capturar audio del micrófono."
            return
        }
        isRecording = true
        recognitionTask = recognizer.recognitionTask(with: req) { [weak self] result, error in
            if let r = result {
                let text = r.bestTranscription.formattedString
                DispatchQueue.main.async {
                    onTranscript(text)
                }
            }
            if error != nil || (result?.isFinal == true) {
                DispatchQueue.main.async {
                    self?.stopRecording()
                }
            }
        }
    }

    func stopRecording() {
        if audioEngine.isRunning {
            audioEngine.stop()
            audioEngine.inputNode.removeTap(onBus: 0)
        }
        recognitionRequest?.endAudio()
        recognitionRequest = nil
        recognitionTask?.cancel()
        recognitionTask = nil
        isRecording = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
