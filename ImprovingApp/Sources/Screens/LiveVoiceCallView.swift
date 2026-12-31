import SwiftUI
import UIKit

// MARK: - Full-Screen Live Voice Call Interface (v1.18.0 Light & Dark Redesign + CORE Audio-Reactive Mascot)

struct LiveVoiceCallView: View {
    @Environment(\.colorScheme) private var colorScheme
    var store: ImprovingStore
    let onDismiss: () -> Void

    @StateObject private var controller = LiveVoiceCallController()

    private var activeEnergy: CGFloat {
        switch controller.state {
        case .speaking:
            return CGFloat(max(controller.outputLevel, 0.18))
        case .listening:
            return CGFloat(controller.inputLevel)
        case .connecting, .requestingPermissions, .thinking, .executingTool:
            return 0.22
        case .muted, .idle, .error, .ended:
            return 0.0
        }
    }

    private var coreCallState: CoreMascotState {
        switch controller.state {
        case .speaking, .listening:
            return .voiceCall
        case .connecting, .requestingPermissions, .thinking, .executingTool:
            return .analyzing
        case .muted:
            return .restSleep
        case .error:
            return .fatigue
        case .idle, .ended:
            return .defaultState
        }
    }

    private var statusDotColor: Color {
        switch controller.state {
        case .speaking: return Color(hex: controller.selectedVoice.accentHex)
        case .listening: return AiRedesignPalette.activeGreen
        case .thinking, .executingTool, .connecting, .requestingPermissions: return AiRedesignPalette.primaryAccent
        case .muted: return AiRedesignPalette.amberPillFg
        case .error: return AiRedesignPalette.coralAccent
        case .idle, .ended: return AiRedesignPalette.textMuted
        }
    }

    private var ringTint: Color {
        switch controller.state {
        case .speaking: return AiRedesignPalette.activeGreen
        case .listening: return AiRedesignPalette.primaryAccent
        case .thinking, .executingTool, .connecting, .requestingPermissions: return AiRedesignPalette.primaryAccent
        case .muted: return AiRedesignPalette.textMuted
        case .error: return AiRedesignPalette.coralAccent
        case .idle, .ended: return AiRedesignPalette.primaryAccent
        }
    }

    var body: some View {
        let _ = colorScheme

        ZStack {
            AiRedesignPalette.canvas
                .ignoresSafeArea()

            VStack(spacing: 0) {
                topBar
                    .padding(.horizontal, 16)
                    .padding(.top, 10)

                Spacer(minLength: 16)

                // Central CORE Biometric Mascot framed by clean concentric acoustic rings
                ZStack {
                    LiveCallAcousticRings(
                        energy: Double(activeEnergy),
                        tint: ringTint,
                        isActive: controller.state == .speaking || controller.state == .listening || controller.state.isBusy
                    )
                    .frame(width: 268, height: 268)

                    CoreMascotView(
                        state: coreCallState,
                        height: 168,
                        audioLevel: Double(activeEnergy),
                        isAssistantSpeaking: controller.state == .speaking,
                        interactive: true,
                        heartRateBpm: store.liveCoreHeartRateBpm,
                        onTap: {
                            if controller.state == .speaking {
                                controller.interruptOrAdvanceTurn()
                            }
                        }
                    )
                }
                .accessibilityLabel("Asistente de voz CORE en directo")

                // Live status line + audio route subtitle + tool toast + error recovery actions
                VStack(spacing: 8) {
                    Text(controller.state.statusLine)
                        .font(.system(size: 19, weight: .semibold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 28)
                        .animation(.easeInOut(duration: 0.2), value: controller.state)

                    if !controller.activeModelName.isEmpty && !controller.state.isBusy {
                        HStack(spacing: 6) {
                            Image(systemName: controller.useSpeaker ? "speaker.wave.2.fill" : "iphone.gen3")
                                .font(.system(size: 10.5, weight: .semibold))
                            Text("CORE · \(controller.useSpeaker ? "Altavoz" : "Auricular")")
                                .font(ImprovingFont.caption(12))
                        }
                        .foregroundColor(AiRedesignPalette.textSecondary)
                    }

                    if let toast = controller.recentToolToast {
                        HStack(spacing: 7) {
                            Image(systemName: toast.hasPrefix("✓") ? "checkmark.circle.fill" : "sparkles")
                                .font(.system(size: 12.5, weight: .bold))
                                .foregroundColor(toast.hasPrefix("✓") ? AiRedesignPalette.activeGreen : AiRedesignPalette.primaryAccent)
                            Text(toast)
                                .font(ImprovingFont.caption(12.5))
                                .fontWeight(.semibold)
                                .foregroundColor(AiRedesignPalette.textPrimary)
                                .lineLimit(2)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(AiLiquidGlassCapsule(tint: toast.hasPrefix("✓") ? AiRedesignPalette.activeGreen : AiRedesignPalette.primaryAccent))
                        .transition(.move(edge: .top).combined(with: .opacity))
                    }

                    if case .error(let msg) = controller.state {
                        HStack(spacing: 10) {
                            if msg.localizedCaseInsensitiveContains("Ajustes") {
                                Button {
                                    if let url = URL(string: UIApplication.openSettingsURLString) {
                                        UIApplication.shared.open(url)
                                    }
                                } label: {
                                    Label("Abrir Ajustes", systemImage: "gearshape.fill")
                                        .font(ImprovingFont.caption(13))
                                        .fontWeight(.semibold)
                                        .foregroundColor(AiRedesignPalette.primaryAccentOnSolid)
                                        .padding(.horizontal, 15)
                                        .padding(.vertical, 9)
                                        .background(Capsule().fill(AiRedesignPalette.primaryAccent))
                                }
                                .buttonStyle(.plain)
                            }
                            Button {
                                AppHaptics.selection()
                                controller.retryCall()
                            } label: {
                                Label("Reintentar", systemImage: "arrow.clockwise")
                                    .font(ImprovingFont.caption(13))
                                    .fontWeight(.semibold)
                                    .foregroundColor(AiRedesignPalette.textPrimary)
                                    .padding(.horizontal, 15)
                                    .padding(.vertical, 9)
                                    .background(Capsule().fill(AiRedesignPalette.card))
                                    .overlay(Capsule().strokeBorder(AiRedesignPalette.cardBorder, lineWidth: 0.9))
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.top, 4)
                    }
                }
                .padding(.top, 14)

                Spacer(minLength: 16)

                // Live streaming captions / example prompt card
                if controller.showCaptions {
                    liveCaptionsPanel
                        .padding(.horizontal, 16)
                        .padding(.bottom, 20)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                // Bottom 3 Call Controls (`Silenciar`, `Turno`, `Colgar`)
                bottomControlsBar
                    .padding(.horizontal, 30)
                    .padding(.bottom, 26)
            }
        }
        .onAppear {
            controller.startCall(store: store)
        }
        .onDisappear {
            controller.endCall()
        }
    }

    // MARK: - Top Bar

    private var topBar: some View {
        HStack(spacing: 8) {
            // Live mode badge + duration timer
            HStack(spacing: 7) {
                Circle()
                    .fill(statusDotColor)
                    .frame(width: 8, height: 8)
                Text(controller.mode.shortBadge)
                    .font(ImprovingFont.caption(12.5))
                    .fontWeight(.semibold)
                    .foregroundColor(AiRedesignPalette.textPrimary)
                    .lineLimit(1)
                Text("·")
                    .foregroundColor(AiRedesignPalette.textMuted)
                Text(controller.formattedDuration)
                    .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                    .foregroundColor(AiRedesignPalette.textPrimary)
            }
            .padding(.horizontal, 13)
            .frame(height: 38)
            .background(
                Capsule()
                    .fill(AiRedesignPalette.card)
                    .shadow(color: AiRedesignPalette.cardShadow, radius: 6, x: 0, y: 2)
            )
            .overlay(Capsule().strokeBorder(AiRedesignPalette.cardBorder, lineWidth: 0.9))

            Spacer(minLength: 6)

            // Voice selector menu (applies immediately on Gemini Live)
            if controller.mode == .geminiLive {
                Menu {
                    Section("Voz del Coach en directo") {
                        ForEach(LiveCoachVoicePreset.allCases) { preset in
                            Button {
                                controller.selectVoice(preset)
                            } label: {
                                if controller.selectedVoice == preset {
                                    Label("\(preset.displayName) · \(preset.subtitle)", systemImage: "checkmark")
                                } else {
                                    Label("\(preset.displayName) · \(preset.subtitle)", systemImage: "waveform")
                                }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(Color(hex: controller.selectedVoice.accentHex))
                            .frame(width: 7.5, height: 7.5)
                        Text(controller.selectedVoice.displayName)
                            .font(ImprovingFont.caption(12.5))
                            .fontWeight(.semibold)
                            .foregroundColor(AiRedesignPalette.textPrimary)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                    }
                    .padding(.horizontal, 12)
                    .frame(height: 38)
                    .background(AiLiquidGlassCapsule(useLiveBlur: true))
                }
                .accessibilityLabel("Elegir voz de la IA")
            }

            // Captions toggle
            AiCircleIconButton(
                systemName: controller.showCaptions ? "captions.bubble.fill" : "captions.bubble",
                size: 38,
                iconSize: 14.5,
                foreground: controller.showCaptions ? AiRedesignPalette.primaryAccent : AiRedesignPalette.textSecondary,
                fill: controller.showCaptions ? AiRedesignPalette.card : AiRedesignPalette.nestedTile
            ) {
                controller.toggleCaptions()
            }
            .accessibilityLabel(controller.showCaptions ? "Ocultar subtítulos" : "Mostrar subtítulos")

            // Speaker / earpiece toggle
            AiCircleIconButton(
                systemName: controller.useSpeaker ? "speaker.wave.2" : "iphone.gen3",
                size: 38,
                iconSize: 14.5,
                foreground: controller.useSpeaker ? AiRedesignPalette.textPrimary : AiRedesignPalette.textSecondary,
                fill: AiRedesignPalette.card
            ) {
                controller.toggleSpeaker()
            }
            .accessibilityLabel(controller.useSpeaker ? "Cambiar a auricular" : "Activar altavoz")
        }
    }

    // MARK: - Live Subtitles / Prompt Card

    private var liveCaptionsPanel: some View {
        let hasAnyText = !controller.transcript.isEmpty
            || !controller.liveUserCaption.isEmpty
            || !controller.liveAssistantCaption.isEmpty

        return AiSurfaceCard(cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 8) {
                if !hasAnyText {
                    HStack(spacing: 12) {
                        Image(systemName: "waveform")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(AiRedesignPalette.bluePillFg)
                            .frame(width: 34, height: 34)
                            .background(Circle().fill(AiRedesignPalette.bluePillBg))

                        Text("Prueba: «¿Cómo voy de recuperación hoy?» o «Apúntame un press banca 4×8 con 80 kg».")
                            .font(ImprovingFont.caption(12.5))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                            .lineSpacing(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 2)
                } else {
                    ScrollViewReader { proxy in
                        ScrollView(showsIndicators: false) {
                            VStack(alignment: .leading, spacing: 9) {
                                ForEach(controller.transcript.suffix(4)) { entry in
                                    captionTurnRow(
                                        speaker: entry.isUser ? "Tú" : "Improving",
                                        isUser: entry.isUser,
                                        text: entry.text,
                                        actions: entry.appliedActions,
                                        isLive: false
                                    )
                                    .id(entry.id)
                                }
                                if !controller.liveUserCaption.isEmpty {
                                    captionTurnRow(
                                        speaker: "Tú",
                                        isUser: true,
                                        text: controller.liveUserCaption,
                                        actions: [],
                                        isLive: true
                                    )
                                    .id("live_user")
                                }
                                if !controller.liveAssistantCaption.isEmpty {
                                    captionTurnRow(
                                        speaker: "Improving",
                                        isUser: false,
                                        text: controller.liveAssistantCaption,
                                        actions: [],
                                        isLive: true
                                    )
                                    .id("live_ai")
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(maxHeight: 148)
                        .onChange(of: controller.transcript.count) { _, _ in
                            scrollToLatestCaption(proxy)
                        }
                        .onChange(of: controller.liveUserCaption) { _, _ in
                            scrollToLatestCaption(proxy)
                        }
                        .onChange(of: controller.liveAssistantCaption) { _, _ in
                            scrollToLatestCaption(proxy)
                        }
                    }
                }
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func scrollToLatestCaption(_ proxy: ScrollViewProxy) {
        withAnimation(.easeOut(duration: 0.18)) {
            if !controller.liveAssistantCaption.isEmpty {
                proxy.scrollTo("live_ai", anchor: .bottom)
            } else if !controller.liveUserCaption.isEmpty {
                proxy.scrollTo("live_user", anchor: .bottom)
            } else if let lastId = controller.transcript.last?.id {
                proxy.scrollTo(lastId, anchor: .bottom)
            }
        }
    }

    private func captionTurnRow(
        speaker: String,
        isUser: Bool,
        text: String,
        actions: [CoachAppliedAction],
        isLive: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(speaker)
                    .font(ImprovingFont.microLabel(10.5))
                    .foregroundColor(isUser ? AiRedesignPalette.primaryAccent : AiRedesignPalette.activeGreen)
                Text(text)
                    .font(ImprovingFont.body(13.5))
                    .foregroundColor(isLive ? AiRedesignPalette.textPrimary : AiRedesignPalette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !actions.isEmpty {
                HStack(spacing: 6) {
                    ForEach(actions.prefix(2)) { act in
                        HStack(spacing: 4) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 10))
                                .foregroundColor(AiRedesignPalette.emeraldPillFg)
                            Text(act.title)
                                .font(ImprovingFont.microLabel(10.5))
                                .foregroundColor(AiRedesignPalette.emeraldPillFg)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(AiRedesignPalette.emeraldPillBg))
                    }
                }
            }
        }
    }

    // MARK: - Bottom Call Controls Bar

    private var bottomControlsBar: some View {
        HStack(spacing: 0) {
            // Left: Mute / Unmute
            VStack(spacing: 8) {
                Button {
                    controller.toggleMute()
                } label: {
                    Image(systemName: controller.isMuted ? "mic.slash" : "mic")
                        .font(.system(size: 20, weight: .medium))
                        .foregroundColor(controller.isMuted ? AiRedesignPalette.primaryAccentOnSolid : AiRedesignPalette.textPrimary)
                        .frame(width: 60, height: 60)
                        .background(
                            ZStack {
                                if controller.isMuted {
                                    Circle()
                                        .fill(AiRedesignPalette.primaryAccent)
                                        .shadow(color: AiRedesignPalette.primaryAccent.opacity(0.40), radius: 12, x: 0, y: 4)
                                } else {
                                    Circle()
                                        .fill(.ultraThinMaterial)
                                        .shadow(color: AiRedesignPalette.cardShadow, radius: 12, x: 0, y: 4)
                                    Circle().fill(AiRedesignPalette.isDark ? Color(hex: 0x131922, alpha: 0.56) : Color(hex: 0xECE9E2, alpha: 0.76))
                                }
                                Circle()
                                    .fill(
                                        LinearGradient(
                                            colors: [AiRedesignPalette.isDark ? Color.white.opacity(0.20) : Color(hex: 0xFAF8F4, alpha: 0.56), .clear],
                                            startPoint: .top,
                                            endPoint: .center
                                        )
                                    )
                            }
                        )
                        .overlay(
                            Circle()
                                .strokeBorder(AiRedesignPalette.glassRimGradient(accent: controller.isMuted ? AiRedesignPalette.primaryAccent : nil), lineWidth: 1.0)
                        )
                }
                .buttonStyle(.plain)
                .accessibilityLabel(controller.isMuted ? "Activar micrófono" : "Silenciar micrófono")

                Text(controller.isMuted ? "Silenciado" : "Silenciar")
                    .font(ImprovingFont.caption(12))
                    .foregroundColor(AiRedesignPalette.textSecondary)
            }

            Spacer()

            // Center: Contextual Interrupt / Turn / Send
            VStack(spacing: 8) {
                let canInterrupt = (controller.state == .speaking)
                let canSendNow = (controller.state == .listening)
                    && (controller.mode != .geminiLive ? !controller.liveUserCaption.isEmpty : true)
                let isBusy = controller.state.isBusy

                Button {
                    controller.interruptOrAdvanceTurn()
                } label: {
                    ZStack {
                        ZStack {
                            Circle()
                                .fill(.ultraThinMaterial)
                                .shadow(color: canInterrupt ? AiRedesignPalette.primaryAccent.opacity(0.32) : AiRedesignPalette.cardShadow, radius: 12, x: 0, y: 4)
                            Circle().fill(AiRedesignPalette.isDark ? Color(hex: 0x131922, alpha: 0.56) : Color(hex: 0xECE9E2, alpha: 0.76))
                            Circle()
                                .fill(
                                    LinearGradient(
                                        colors: [AiRedesignPalette.isDark ? Color.white.opacity(0.20) : Color(hex: 0xFAF8F4, alpha: 0.56), .clear],
                                        startPoint: .top,
                                        endPoint: .center
                                    )
                                )
                        }
                        .frame(width: 60, height: 60)
                        .overlay(
                            Circle()
                                .strokeBorder(
                                    AiRedesignPalette.glassRimGradient(accent: canInterrupt ? AiRedesignPalette.primaryAccent : nil),
                                    lineWidth: canInterrupt ? 1.2 : 1.0
                                )
                        )
                        if isBusy {
                            ProgressView()
                                .tint(AiRedesignPalette.primaryAccent)
                                .scaleEffect(0.92)
                        } else if canInterrupt {
                            Image(systemName: "hand.raised.fill")
                                .font(.system(size: 19, weight: .semibold))
                                .foregroundColor(AiRedesignPalette.primaryAccent)
                        } else if canSendNow && controller.mode != .geminiLive {
                            Image(systemName: "arrow.up")
                                .font(.system(size: 19, weight: .bold))
                                .foregroundColor(AiRedesignPalette.primaryAccent)
                        } else {
                            Image(systemName: "arrow.2.circlepath")
                                .font(.system(size: 19, weight: .medium))
                                .foregroundColor(controller.isMuted ? AiRedesignPalette.textMuted : AiRedesignPalette.textPrimary)
                        }
                    }
                }
                .buttonStyle(.plain)
                .disabled(isBusy || controller.isMuted || (!canInterrupt && !canSendNow))
                .accessibilityLabel(canInterrupt ? "Interrumpir al coach" : "Finalizar turno de voz")

                Text(canInterrupt ? "Interrumpir" : (controller.mode != .geminiLive && canSendNow ? "Enviar ya" : "Turno"))
                    .font(ImprovingFont.caption(12))
                    .foregroundColor(AiRedesignPalette.textSecondary)
            }

            Spacer()

            // Right: Hang Up (Glossy Coral Crystal)
            VStack(spacing: 8) {
                Button {
                    AppHaptics.mediumImpact()
                    controller.endCall()
                    onDismiss()
                } label: {
                    Image(systemName: "phone.down")
                        .font(.system(size: 21, weight: .semibold))
                        .foregroundColor(.white)
                        .frame(width: 60, height: 60)
                        .background(
                            ZStack {
                                Circle()
                                    .fill(AiRedesignPalette.coralAccent)
                                    .shadow(color: AiRedesignPalette.coralAccent.opacity(0.45), radius: 14, x: 0, y: 4)
                                Circle()
                                    .fill(
                                        LinearGradient(
                                            colors: [Color.white.opacity(0.28), .clear],
                                            startPoint: .top,
                                            endPoint: .center
                                        )
                                    )
                            }
                        )
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.28), lineWidth: 0.9))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Colgar llamada")

                Text("Colgar")
                    .font(ImprovingFont.caption(12))
                    .foregroundColor(AiRedesignPalette.textSecondary)
            }
        }
    }
}

// MARK: - Minimal Architectural Concentric Acoustic Rings Around CORE

private struct LiveCallAcousticRings: View {
    let energy: Double
    let tint: Color
    let isActive: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let isDark = BevelColors.isDarkMode || colorScheme == .dark
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: reduceMotion || !isActive)) { timeline in
            let t = reduceMotion ? 0.0 : timeline.date.timeIntervalSinceReferenceDate
            let clamped = min(max(energy, 0.0), 1.0)
            Canvas { ctx, size in
                let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
                let baseR = min(size.width, size.height) * 0.34
                for idx in 0..<3 {
                    let f = Double(idx)
                    let pulse = isActive ? sin(t * 2.1 - f * 0.9) * (3.0 + clamped * 6.5) : 0.0
                    let r = baseR * CGFloat(1.0 + f * 0.19) + CGFloat(pulse + clamped * (8.0 + f * 4.0))
                    let rect = CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)
                    let baseAlpha = isDark ? (0.17 - f * 0.04) : (0.14 - f * 0.03)
                    let strokeAlpha = max(0.04, baseAlpha + clamped * 0.12)
                    ctx.stroke(
                        Path(ellipseIn: rect),
                        with: .color(tint.opacity(strokeAlpha)),
                        lineWidth: 1.0
                    )
                }
            }
        }
        .accessibilityHidden(true)
    }
}
