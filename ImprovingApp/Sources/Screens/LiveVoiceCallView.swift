import SwiftUI
import UIKit

// MARK: - Full-Screen Live Voice Call Interface (ChatGPT Voice / Gemini Live Experience)

struct LiveVoiceCallView: View {
    var store: ImprovingStore
    let onDismiss: () -> Void

    @StateObject private var controller = LiveVoiceCallController()

    private var activeEnergy: CGFloat {
        switch controller.state {
        case .speaking:
            return CGFloat(max(controller.outputLevel, 0.16))
        case .listening:
            return CGFloat(controller.inputLevel)
        case .connecting, .requestingPermissions, .thinking, .executingTool:
            return 0.22
        case .muted, .idle, .error, .ended:
            return 0.0
        }
    }

    private var orbPalette: (primary: Color, secondary: Color, glow: Color) {
        switch controller.state {
        case .speaking:
            let presetAccent = Color(hex: controller.selectedVoice.accentHex)
            return (presetAccent, BevelColors.bioTeal, presetAccent)
        case .listening:
            return (BevelColors.skyBlue, BevelColors.bioTeal, BevelColors.skyBlue)
        case .thinking, .executingTool:
            return (BevelColors.periwinkleStart, BevelColors.indigoEnd, BevelColors.indigoEnd)
        case .connecting, .requestingPermissions:
            return (BevelColors.indigoEnd, BevelColors.skyBlue, BevelColors.indigoEnd)
        case .muted:
            return (Color(hex: 0x64748B), Color(hex: 0x334155), Color(hex: 0x475569))
        case .error:
            return (BevelColors.coralHigh, BevelColors.amberStart, BevelColors.coralHigh)
        case .idle, .ended:
            return (BevelColors.indigoEnd, BevelColors.skyBlue, BevelColors.indigoEnd)
        }
    }

    private var statusDotColor: Color {
        switch controller.state {
        case .speaking: return Color(hex: controller.selectedVoice.accentHex)
        case .listening: return BevelColors.greenPrimary
        case .thinking, .executingTool, .connecting, .requestingPermissions: return BevelColors.skyBlue
        case .muted: return BevelColors.amberStart
        case .error: return BevelColors.coralHigh
        case .idle, .ended: return Color.white.opacity(0.45)
        }
    }

    var body: some View {
        ZStack {
            // Deep immersive cosmic call backdrop
            LinearGradient(
                colors: [
                    Color(hex: 0x070910),
                    Color(hex: 0x0E1322),
                    Color(hex: 0x090C14)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            // Ambient reactive breathing aurora behind orb
            RadialGradient(
                colors: [
                    orbPalette.glow.opacity(0.24 + Double(activeEnergy) * 0.18),
                    orbPalette.secondary.opacity(0.08),
                    Color.clear
                ],
                center: UnitPoint(x: 0.5, y: 0.42),
                startRadius: 24,
                endRadius: 340
            )
            .ignoresSafeArea()
            .animation(.easeInOut(duration: 0.45), value: controller.state)

            VStack(spacing: 0) {
                topBar
                    .padding(.horizontal, 16)
                    .padding(.top, 10)

                Spacer(minLength: 16)

                // Central reactive 60fps audio orb
                LiveVoiceAudioOrb(
                    energy: activeEnergy,
                    primaryColor: orbPalette.primary,
                    secondaryColor: orbPalette.secondary,
                    state: controller.state
                )
                .frame(width: 248, height: 248)
                .contentShape(Circle())
                .onTapGesture {
                    if controller.state == .speaking {
                        controller.interruptOrAdvanceTurn()
                    }
                }
                .accessibilityLabel("Esfera de voz en directo")

                // Live state caption + active engine/audio subtitle + action feedback toast
                VStack(spacing: 8) {
                    Text(controller.state.statusLine)
                        .font(ImprovingFont.cardTitle(16))
                        .foregroundColor(.white.opacity(0.92))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 28)
                        .animation(.easeInOut(duration: 0.2), value: controller.state)

                    if !controller.activeModelName.isEmpty && !controller.state.isBusy {
                        HStack(spacing: 6) {
                            Image(systemName: controller.useSpeaker ? "speaker.wave.2.fill" : "iphone.gen3")
                                .font(.system(size: 10.5, weight: .semibold))
                            Text("\(controller.activeModelName) · \(controller.useSpeaker ? "Altavoz" : "Auricular")")
                                .font(ImprovingFont.caption(11.5))
                        }
                        .foregroundColor(.white.opacity(0.52))
                    }

                    if let toast = controller.recentToolToast {
                        HStack(spacing: 7) {
                            Image(systemName: toast.hasPrefix("✓") ? "checkmark.circle.fill" : "sparkles")
                                .font(.system(size: 12.5, weight: .bold))
                                .foregroundColor(toast.hasPrefix("✓") ? BevelColors.greenPrimary : BevelColors.skyBlue)
                            Text(toast)
                                .font(ImprovingFont.caption(12.5))
                                .fontWeight(.semibold)
                                .foregroundColor(.white.opacity(0.94))
                                .lineLimit(2)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(Color.white.opacity(0.11)))
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.8))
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
                                        .foregroundColor(.white)
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 9)
                                        .background(Capsule().fill(BevelColors.skyBlue))
                                }
                            }
                            Button {
                                AppHaptics.selection()
                                controller.retryCall()
                            } label: {
                                Label("Reintentar", systemImage: "arrow.clockwise")
                                    .font(ImprovingFont.caption(13))
                                    .fontWeight(.semibold)
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 9)
                                    .background(Capsule().fill(Color.white.opacity(0.14)))
                                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.22), lineWidth: 0.8))
                            }
                        }
                        .padding(.top, 4)
                    }
                }
                .padding(.top, 18)

                Spacer(minLength: 14)

                // Live streaming captions card
                if controller.showCaptions {
                    liveCaptionsPanel
                        .padding(.horizontal, 16)
                        .padding(.bottom, 18)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                // Bottom call controls bar
                bottomControlsBar
                    .padding(.horizontal, 26)
                    .padding(.bottom, 26)
            }
        }
        .preferredColorScheme(.dark)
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
            // Live badge + duration timer
            HStack(spacing: 7) {
                Circle()
                    .fill(statusDotColor)
                    .frame(width: 8, height: 8)
                    .shadow(color: statusDotColor.opacity(0.8), radius: 4)
                Text(controller.mode.shortBadge)
                    .font(ImprovingFont.caption(12))
                    .fontWeight(.semibold)
                    .foregroundColor(.white.opacity(0.92))
                    .lineLimit(1)
                Text("·")
                    .foregroundColor(.white.opacity(0.4))
                Text(controller.formattedDuration)
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundColor(.white.opacity(0.75))
            }
            .padding(.horizontal, 12)
            .frame(height: 36)
            .background(Capsule().fill(Color.white.opacity(0.09)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.15), lineWidth: 0.8))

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
                    HStack(spacing: 5) {
                        Circle()
                            .fill(Color(hex: controller.selectedVoice.accentHex))
                            .frame(width: 7, height: 7)
                        Text(controller.selectedVoice.displayName)
                            .font(ImprovingFont.caption(12))
                            .fontWeight(.semibold)
                            .foregroundColor(.white.opacity(0.92))
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundColor(.white.opacity(0.6))
                    }
                    .padding(.horizontal, 11)
                    .frame(height: 36)
                    .background(Capsule().fill(Color.white.opacity(0.09)))
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.15), lineWidth: 0.8))
                }
                .accessibilityLabel("Elegir voz de la IA")
            }

            // Captions toggle
            Button {
                controller.toggleCaptions()
            } label: {
                Image(systemName: controller.showCaptions ? "captions.bubble.fill" : "captions.bubble")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(controller.showCaptions ? BevelColors.skyBlue : .white.opacity(0.72))
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(Color.white.opacity(controller.showCaptions ? 0.14 : 0.08)))
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.16), lineWidth: 0.8))
            }
            .accessibilityLabel(controller.showCaptions ? "Ocultar subtítulos" : "Mostrar subtítulos")

            // Speaker / earpiece toggle
            Button {
                controller.toggleSpeaker()
            } label: {
                Image(systemName: controller.useSpeaker ? "speaker.wave.2.fill" : "iphone.gen3")
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundColor(controller.useSpeaker ? .white : .white.opacity(0.72))
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(Color.white.opacity(controller.useSpeaker ? 0.14 : 0.08)))
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.16), lineWidth: 0.8))
            }
            .accessibilityLabel(controller.useSpeaker ? "Cambiar a auricular" : "Activar altavoz")
        }
    }

    // MARK: - Live Subtitles Card

    private var liveCaptionsPanel: some View {
        let hasAnyText = !controller.transcript.isEmpty
            || !controller.liveUserCaption.isEmpty
            || !controller.liveAssistantCaption.isEmpty

        return VStack(alignment: .leading, spacing: 8) {
            if !hasAnyText {
                HStack(spacing: 8) {
                    Image(systemName: "waveform.and.mic")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(BevelColors.skyBlue)
                    Text("Prueba: «¿Cómo voy de recuperación hoy?» o «Apúntame un press banca 4×8 con 80 kg».")
                        .font(ImprovingFont.caption(12.5))
                        .foregroundColor(.white.opacity(0.68))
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
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color.white.opacity(0.07))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Color.white.opacity(0.13), lineWidth: 0.8)
        )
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
                    .foregroundColor(isUser ? BevelColors.skyBlue : Color(hex: controller.selectedVoice.accentHex))
                Text(text)
                    .font(ImprovingFont.body(13.5))
                    .foregroundColor(.white.opacity(isLive ? 0.96 : 0.72))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !actions.isEmpty {
                HStack(spacing: 6) {
                    ForEach(actions.prefix(2)) { act in
                        HStack(spacing: 4) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 10))
                                .foregroundColor(BevelColors.greenPrimary)
                            Text(act.title)
                                .font(ImprovingFont.microLabel(10.5))
                                .foregroundColor(BevelColors.greenPrimary)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(BevelColors.greenPrimary.opacity(0.14)))
                    }
                }
            }
        }
    }

    // MARK: - Bottom Call Controls Bar

    private var bottomControlsBar: some View {
        HStack(spacing: 0) {
            // Left: Mute / Unmute
            VStack(spacing: 7) {
                Button {
                    controller.toggleMute()
                } label: {
                    Image(systemName: controller.isMuted ? "mic.slash.fill" : "mic.fill")
                        .font(.system(size: 21, weight: .semibold))
                        .foregroundColor(controller.isMuted ? Color(hex: 0x0E1322) : .white)
                        .frame(width: 60, height: 60)
                        .background(
                            Circle().fill(controller.isMuted ? Color.white : Color.white.opacity(0.13))
                        )
                        .overlay(
                            Circle().strokeBorder(Color.white.opacity(controller.isMuted ? 0.0 : 0.2), lineWidth: 1)
                        )
                }
                .accessibilityLabel(controller.isMuted ? "Activar micrófono" : "Silenciar micrófono")

                Text(controller.isMuted ? "Silenciado" : "Silenciar")
                    .font(ImprovingFont.caption(11.5))
                    .foregroundColor(.white.opacity(0.72))
            }

            Spacer()

            // Center: Contextual Interrupt / Send Turn / Status
            VStack(spacing: 7) {
                let canInterrupt = (controller.state == .speaking)
                let canSendNow = (controller.state == .listening)
                    && (controller.mode != .geminiLive ? !controller.liveUserCaption.isEmpty : true)
                let isBusy = controller.state.isBusy

                Button {
                    controller.interruptOrAdvanceTurn()
                } label: {
                    ZStack {
                        Circle()
                            .fill(canInterrupt ? Color.white.opacity(0.2) : Color.white.opacity(0.1))
                            .frame(width: 56, height: 56)
                            .overlay(
                                Circle().strokeBorder(Color.white.opacity(canInterrupt ? 0.34 : 0.16), lineWidth: 1)
                            )
                        if isBusy {
                            ProgressView()
                                .tint(.white)
                                .scaleEffect(0.95)
                        } else if canInterrupt {
                            Image(systemName: "hand.raised.fill")
                                .font(.system(size: 19, weight: .semibold))
                                .foregroundColor(.white)
                        } else if canSendNow && controller.mode != .geminiLive {
                            Image(systemName: "arrow.up")
                                .font(.system(size: 19, weight: .bold))
                                .foregroundColor(BevelColors.skyBlue)
                        } else {
                            Image(systemName: "waveform")
                                .font(.system(size: 19, weight: .semibold))
                                .foregroundColor(controller.isMuted ? .white.opacity(0.35) : BevelColors.skyBlue)
                        }
                    }
                }
                .disabled(isBusy || controller.isMuted || (!canInterrupt && !canSendNow))
                .accessibilityLabel(canInterrupt ? "Interrumpir al coach" : "Finalizar turno de voz")

                Text(canInterrupt ? "Interrumpir" : (controller.mode != .geminiLive && canSendNow ? "Enviar ya" : "Turno"))
                    .font(ImprovingFont.caption(11.5))
                    .foregroundColor(.white.opacity(0.72))
            }

            Spacer()

            // Right: Hang up
            VStack(spacing: 7) {
                Button {
                    AppHaptics.mediumImpact()
                    controller.endCall()
                    onDismiss()
                } label: {
                    Image(systemName: "phone.down.fill")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundColor(.white)
                        .frame(width: 66, height: 66)
                        .background(
                            Circle().fill(
                                LinearGradient(
                                    colors: [Color(hex: 0xEF4444), Color(hex: 0xDC2626)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                        )
                        .shadow(color: Color(hex: 0xEF4444).opacity(0.45), radius: 14, y: 4)
                }
                .accessibilityLabel("Colgar llamada")

                Text("Colgar")
                    .font(ImprovingFont.caption(11.5))
                    .foregroundColor(.white.opacity(0.78))
            }
        }
    }
}

// MARK: - 60fps Fluid Audio-Reactive Orb

private struct LiveVoiceAudioOrb: View {
    let energy: CGFloat
    let primaryColor: Color
    let secondaryColor: Color
    let state: LiveVoiceCallState

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            let clampedEnergy = min(max(Double(energy), 0.0), 1.0)
            let breath = sin(t * 2.1) * 0.045
            let coreScale = 1.0 + breath + clampedEnergy * 0.16

            ZStack {
                // Organic multi-ring fluid wave canvas
                Canvas { ctx, size in
                    let center = CGPoint(x: size.width / 2.0, y: size.height / 2.0)
                    let baseRadius = min(size.width, size.height) * 0.30

                    // Outer soft ambient ring
                    for ringIdx in 0..<3 {
                        let ringFactor = Double(ringIdx)
                        let radius = baseRadius * (1.16 + ringFactor * 0.16 + clampedEnergy * (0.24 + ringFactor * 0.07))
                        let wobbleAmp = (3.5 + clampedEnergy * 15.0) * (1.0 + ringFactor * 0.2)
                        let freqA = 3.0 + ringFactor
                        let freqB = 5.0 - ringFactor
                        let speed = (state == .speaking ? 3.2 : (state == .listening ? 2.4 : 1.5)) * (ringIdx % 2 == 0 ? 1.0 : -0.85)

                        var path = Path()
                        let steps = 72
                        for step in 0...steps {
                            let angle = (Double(step) / Double(steps)) * Double.pi * 2.0
                            let wave = sin(angle * freqA + t * speed + ringFactor * 1.4) * wobbleAmp
                                + cos(angle * freqB - t * speed * 0.7) * (wobbleAmp * 0.45)
                            let r = radius + wave
                            let pt = CGPoint(
                                x: center.x + CGFloat(cos(angle) * r),
                                y: center.y + CGFloat(sin(angle) * r)
                            )
                            if step == 0 {
                                path.move(to: pt)
                            } else {
                                path.addLine(to: pt)
                            }
                        }
                        path.closeSubpath()

                        let ringColor = ringIdx == 0 ? primaryColor : secondaryColor
                        let fillOpacity = max(0.04, (0.14 - ringFactor * 0.035) + clampedEnergy * 0.08)
                        let strokeOpacity = max(0.10, (0.36 - ringFactor * 0.09) + clampedEnergy * 0.22)
                        ctx.fill(path, with: .color(ringColor.opacity(fillOpacity)))
                        ctx.stroke(path, with: .color(ringColor.opacity(strokeOpacity)), lineWidth: 1.2)
                    }
                }

                // Luminous liquid core sphere
                Circle()
                    .fill(
                        RadialGradient(
                            colors: [
                                Color.white.opacity(0.92),
                                primaryColor.opacity(0.92),
                                secondaryColor.opacity(0.86),
                                Color(hex: 0x111827).opacity(0.95)
                            ],
                            center: UnitPoint(x: 0.36, y: 0.32),
                            startRadius: 6,
                            endRadius: 72
                        )
                    )
                    .frame(width: 122, height: 122)
                    .overlay(
                        Circle()
                            .strokeBorder(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.55), primaryColor.opacity(0.25), Color.clear],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 1.5
                            )
                    )
                    .shadow(color: primaryColor.opacity(0.45 + clampedEnergy * 0.3), radius: 26 + CGFloat(clampedEnergy) * 14)
                    .scaleEffect(coreScale)

                // Center state glyph
                centerSymbol(t: t, energy: clampedEnergy)
                    .scaleEffect(0.96 + clampedEnergy * 0.08)
            }
        }
    }

    @ViewBuilder
    private func centerSymbol(t: TimeInterval, energy: Double) -> some View {
        switch state {
        case .muted:
            Image(systemName: "mic.slash.fill")
                .font(.system(size: 30, weight: .semibold))
                .foregroundColor(.white.opacity(0.92))
        case .error:
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 30, weight: .semibold))
                .foregroundColor(.white.opacity(0.94))
        case .executingTool:
            Image(systemName: "wand.and.stars")
                .font(.system(size: 28, weight: .semibold))
                .foregroundColor(.white.opacity(0.95))
        default:
            // Live 5-bar equalizer animated by real mic/AI audio amplitude
            HStack(spacing: 5.5) {
                ForEach(0..<5, id: \.self) { idx in
                    let offset = Double(idx) * 0.85
                    let centerBias = idx == 2 ? 1.0 : (idx == 1 || idx == 3 ? 0.78 : 0.52)
                    let motion = abs(sin(t * (state == .speaking ? 6.5 : 4.2) + offset))
                    let barH = CGFloat(10.0 + (motion * 10.0 + energy * 34.0) * centerBias)
                    Capsule()
                        .fill(Color.white.opacity(0.94))
                        .frame(width: 5.5, height: min(max(barH, 8), 46))
                }
            }
        }
    }
}
