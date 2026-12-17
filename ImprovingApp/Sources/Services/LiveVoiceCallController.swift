import Foundation
import AVFoundation
import Speech
import SwiftUI
import UIKit

// MARK: - Live Voice Call Models & Presets

enum LiveCoachVoicePreset: String, CaseIterable, Identifiable, Codable, Sendable {
    case aoede = "Aoede"
    case kore = "Kore"
    case puck = "Puck"
    case fenrir = "Fenrir"
    case charon = "Charon"
    case zephyr = "Zephyr"

    var id: String { rawValue }

    var displayName: String { rawValue }

    var subtitle: String {
        switch self {
        case .aoede: return "Cálida y natural"
        case .kore: return "Clara y serena"
        case .puck: return "Enérgica y cercana"
        case .fenrir: return "Grave y directa"
        case .charon: return "Pausada y técnica"
        case .zephyr: return "Ligera y ágil"
        }
    }

    var accentHex: UInt64 {
        switch self {
        case .aoede: return 0x3BD671
        case .kore: return 0x60A5FA
        case .puck: return 0xF59E0B
        case .fenrir: return 0xEC7D42
        case .charon: return 0x818CF8
        case .zephyr: return 0x2DD4BF
        }
    }
}

enum LiveVoiceCallMode: String, Equatable {
    case geminiLive = "Gemini Live · Voz nativa"
    case appleIntelligenceHandsFree = "Llamada · Apple Intelligence"
    case handsFreeTurnBased = "Llamada · Manos libres"

    var shortBadge: String {
        switch self {
        case .geminiLive: return "Gemini Live"
        case .appleIntelligenceHandsFree: return "Apple Int."
        case .handsFreeTurnBased: return "Manos libres"
        }
    }
}

enum LiveVoiceCallState: Equatable {
    case idle
    case requestingPermissions
    case connecting
    case listening
    case thinking
    case executingTool(String)
    case speaking
    case muted
    case error(String)
    case ended

    var isBusy: Bool {
        switch self {
        case .requestingPermissions, .connecting, .thinking, .executingTool:
            return true
        case .idle, .listening, .speaking, .muted, .error, .ended:
            return false
        }
    }

    var statusLine: String {
        switch self {
        case .idle: return "Listo para llamar"
        case .requestingPermissions: return "Comprobando permiso de micrófono…"
        case .connecting: return "Conectando con Improving IA…"
        case .listening: return "Escuchando… habla con naturalidad"
        case .thinking: return "Pensando…"
        case .executingTool(let label): return label
        case .speaking: return "Hablando… puedes interrumpirme cuando quieras"
        case .muted: return "Micrófono silenciado"
        case .error(let msg): return msg
        case .ended: return "Llamada finalizada"
        }
    }
}

struct LiveCallTranscriptEntry: Identifiable, Equatable {
    let id: String
    let isUser: Bool
    var text: String
    let timestampLabel: String
    var appliedActions: [CoachAppliedAction] = []
}

struct LiveServerToolCallItem: Equatable, Sendable {
    let id: String
    let name: String
    let argsJson: String
}

struct LiveServerEvent: Equatable, Sendable {
    var setupComplete: Bool = false
    var audioChunks24k: [Data] = []
    var inputTranscriptDelta: String? = nil
    var outputTranscriptDelta: String? = nil
    var interrupted: Bool = false
    var turnComplete: Bool = false
    var toolCalls: [LiveServerToolCallItem] = []
    var goAwayTimeLeft: String? = nil
}

// MARK: - Pure Gemini Live API (`BidiGenerateContent` v1beta) Wire Protocol

enum LiveVoiceCallProtocol {
    static let bidiEndpointBase = "wss://generativelanguage.googleapis.com/ws/google.ai.generativelanguage.v1beta.GenerativeService.BidiGenerateContent"

    static func buildWebSocketURL(apiKey: String) -> URL? {
        let clean = GeminiCoachService.sanitizeApiKey(apiKey)
        guard !clean.isEmpty else { return nil }
        var comps = URLComponents(string: bidiEndpointBase)
        comps?.queryItems = [URLQueryItem(name: "key", value: clean)]
        return comps?.url
    }

    static func buildSetupMessage(
        model: String,
        voiceName: String,
        systemInstruction: String,
        includeTools: Bool
    ) -> [String: Any] {
        let modelPath = model.hasPrefix("models/") ? model : "models/\(model)"
        var setup: [String: Any] = [
            "model": modelPath,
            "generationConfig": [
                "responseModalities": ["AUDIO"],
                "speechConfig": [
                    "voiceConfig": [
                        "prebuiltVoiceConfig": [
                            "voiceName": voiceName
                        ]
                    ]
                ]
            ],
            "systemInstruction": [
                "parts": [
                    ["text": systemInstruction]
                ]
            ],
            "inputAudioTranscription": [String: Any](),
            "outputAudioTranscription": [String: Any]()
        ]
        if includeTools {
            setup["tools"] = [
                ["functionDeclarations": GeminiCoachService.coachToolDeclarations]
            ]
        }
        return ["setup": setup]
    }

    static func buildRealtimeAudioMessage(pcm16kData: Data) -> [String: Any] {
        [
            "realtimeInput": [
                "audio": [
                    "mimeType": "audio/pcm;rate=16000",
                    "data": pcm16kData.base64EncodedString()
                ]
            ]
        ]
    }

    static func buildAudioStreamEndMessage() -> [String: Any] {
        [
            "realtimeInput": [
                "audioStreamEnd": true
            ]
        ]
    }

    static func buildClientGreetingMessage(prompt: String) -> [String: Any] {
        [
            "clientContent": [
                "turns": [
                    [
                        "role": "user",
                        "parts": [["text": prompt]]
                    ]
                ],
                "turnComplete": true
            ]
        ]
    }

    static func buildToolResponseMessage(
        id: String,
        name: String,
        responseDict: [String: Any]
    ) -> [String: Any] {
        [
            "toolResponse": [
                "functionResponses": [
                    [
                        "id": id,
                        "name": name,
                        "response": responseDict
                    ]
                ]
            ]
        ]
    }

    /// Parses every field in a `BidiGenerateContentServerMessage` frame simultaneously (multiple parts may arrive in one event).
    static func parseServerEvent(from json: [String: Any]) -> LiveServerEvent {
        var event = LiveServerEvent()
        if json["setupComplete"] != nil {
            event.setupComplete = true
        }
        if let goAway = json["goAway"] as? [String: Any] {
            event.goAwayTimeLeft = (goAway["timeLeft"] as? String) ?? "pronto"
        }
        if let sc = json["serverContent"] as? [String: Any] {
            if (sc["interrupted"] as? Bool) == true {
                event.interrupted = true
            }
            if (sc["turnComplete"] as? Bool) == true {
                event.turnComplete = true
            }
            if let inTrans = sc["inputTranscription"] as? [String: Any],
               let txt = inTrans["text"] as? String, !txt.isEmpty {
                event.inputTranscriptDelta = txt
            }
            if let outTrans = sc["outputTranscription"] as? [String: Any],
               let txt = outTrans["text"] as? String, !txt.isEmpty {
                event.outputTranscriptDelta = txt
            }
            if let modelTurn = sc["modelTurn"] as? [String: Any],
               let parts = modelTurn["parts"] as? [[String: Any]] {
                for part in parts {
                    if let inline = part["inlineData"] as? [String: Any],
                       let b64 = inline["data"] as? String,
                       let audioBytes = Data(base64Encoded: b64),
                       !audioBytes.isEmpty {
                        event.audioChunks24k.append(audioBytes)
                    }
                }
            }
        }
        if let tc = json["toolCall"] as? [String: Any],
           let calls = tc["functionCalls"] as? [[String: Any]] {
            for call in calls {
                guard let name = call["name"] as? String, !name.isEmpty else { continue }
                let callId = (call["id"] as? String) ?? UUID().uuidString
                let argsObj = (call["args"] as? [String: Any]) ?? [:]
                let argsJson: String = {
                    if let data = try? JSONSerialization.data(withJSONObject: argsObj, options: []),
                       let s = String(data: data, encoding: .utf8) {
                        return s
                    }
                    return "{}"
                }()
                event.toolCalls.append(LiveServerToolCallItem(id: callId, name: name, argsJson: argsJson))
            }
        }
        return event
    }

    static func convertInt16PcmToFloat32Buffer(
        pcmData: Data,
        format: AVAudioFormat
    ) -> (buffer: AVAudioPCMBuffer, rms: Float)? {
        let frameCount = pcmData.count / 2
        guard frameCount > 0 else { return nil }
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frameCount)) else {
            return nil
        }
        buffer.frameLength = AVAudioFrameCount(frameCount)
        guard let dst = buffer.floatChannelData?[0] else { return nil }

        var sumSq: Float = 0.0
        pcmData.withUnsafeBytes { rawBuf in
            for i in 0..<frameCount {
                let rawSample = rawBuf.loadUnaligned(fromByteOffset: i * 2, as: Int16.self)
                let sample = Float(Int16(littleEndian: rawSample)) / 32768.0
                dst[i] = sample
                sumSq += sample * sample
            }
        }
        let rms = sqrt(sumSq / Float(max(frameCount, 1)))
        let normalized = min(max(rms * 3.8, 0.0), 1.0)
        return (buffer, normalized.isFinite ? normalized : 0.0)
    }

    static func humanToolStatusLabel(for toolName: String) -> String {
        switch toolName {
        case "log_workout": return "Registrando entrenamiento con FC real…"
        case "edit_or_delete_workout": return "Actualizando entrenamiento…"
        case "log_meal", "edit_meal", "delete_meal": return "Actualizando nutrición…"
        case "add_quick_nutrient": return "Registrando hidratación/nutriente…"
        case "toggle_journal_habit": return "Actualizando tu diario…"
        case "configure_app_settings", "update_user_profile", "update_goals_or_sleep_plan":
            return "Ajustando tu configuración…"
        case "create_calendar_event": return "Guardando en tu calendario…"
        case "create_or_update_workout_routine": return "Actualizando rutina de fuerza…"
        case "log_body_measurement": return "Guardando medición corporal…"
        case "save_coach_memory": return "Guardando en tu memoria…"
        default: return "Aplicando cambio en Improving…"
        }
    }
}

// MARK: - Full-Duplex Hardware-AEC Audio I/O (16 kHz Int16 Mic Capture + 24 kHz Float32 Playback)

final class LiveAudioDuplexIO: @unchecked Sendable {
    private let audioEngine = AVAudioEngine()
    private let playerNode = AVAudioPlayerNode()
    private let stateLock = NSLock()
    private let ioQueue = DispatchQueue(label: "com.improving.livevoice.audio", qos: .userInitiated)

    private let targetInputFormat: AVAudioFormat
    private let playbackFormat: AVAudioFormat
    private var converter: AVAudioConverter?
    private var lastConverterSourceFormat: AVAudioFormat?
    private var pcmAccumulator = Data()
    private var pendingPlaybackBuffers: Int = 0
    private var isRunning: Bool = false
    private var isMutedFlag: Bool = false

    var onMicChunk16k: (@Sendable (Data, Float) -> Void)?
    var onOutputLevel: (@Sendable (Float) -> Void)?
    var onPlaybackDrained: (@Sendable () -> Void)?

    init() {
        self.targetInputFormat = AVAudioFormat(
            commonFormat: .pcmFormatInt16,
            sampleRate: 16_000,
            channels: 1,
            interleaved: true
        )!
        self.playbackFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: 24_000,
            channels: 1,
            interleaved: false
        )!
    }

    func setMuted(_ muted: Bool) {
        stateLock.lock()
        isMutedFlag = muted
        if muted { pcmAccumulator.removeAll(keepingCapacity: true) }
        stateLock.unlock()
    }

    func setSpeakerOutput(_ speaker: Bool) {
        let session = AVAudioSession.sharedInstance()
        try? session.overrideOutputAudioPort(speaker ? .speaker : .none)
    }

    func start(useSpeaker: Bool) throws {
        stop()

        let session = AVAudioSession.sharedInstance()
        try session.setCategory(
            .playAndRecord,
            mode: .voiceChat,
            options: [.defaultToSpeaker, .allowBluetooth, .allowBluetoothA2DP]
        )
        try? session.setPreferredSampleRate(16_000)
        try? session.setPreferredIOBufferDuration(0.02)
        try session.setActive(true, options: [])
        if !useSpeaker {
            try? session.overrideOutputAudioPort(.none)
        }

        // Hardware Acoustic Echo Cancellation (AEC) so speaker voice never triggers false barge-in
        let inputNode = audioEngine.inputNode
        try? inputNode.setVoiceProcessingEnabled(true)

        if !audioEngine.attachedNodes.contains(playerNode) {
            audioEngine.attach(playerNode)
        }
        audioEngine.connect(playerNode, to: audioEngine.mainMixerNode, format: playbackFormat)

        inputNode.removeTap(onBus: 0)
        // Passing format: nil tracks actual hardware format safely across Speaker / Earpiece / AirPods
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: nil) { [weak self] buffer, _ in
            self?.processMicBuffer(buffer)
        }

        audioEngine.prepare()
        try audioEngine.start()
        playerNode.play()

        stateLock.lock()
        isRunning = true
        pendingPlaybackBuffers = 0
        pcmAccumulator.removeAll(keepingCapacity: true)
        stateLock.unlock()
    }

    func enqueuePlaybackPcm24k(_ pcmData: Data) {
        guard let converted = LiveVoiceCallProtocol.convertInt16PcmToFloat32Buffer(pcmData: pcmData, format: playbackFormat) else {
            return
        }
        stateLock.lock()
        guard isRunning else {
            stateLock.unlock()
            return
        }
        pendingPlaybackBuffers += 1
        stateLock.unlock()

        onOutputLevel?(converted.rms)
        if !playerNode.isPlaying {
            playerNode.play()
        }
        playerNode.scheduleBuffer(converted.buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
            guard let self else { return }
            self.stateLock.lock()
            self.pendingPlaybackBuffers = max(0, self.pendingPlaybackBuffers - 1)
            let drained = (self.pendingPlaybackBuffers == 0)
            self.stateLock.unlock()
            if drained {
                self.onOutputLevel?(0.0)
                self.onPlaybackDrained?()
            }
        }
    }

    func flushPlayback() {
        stateLock.lock()
        pendingPlaybackBuffers = 0
        let running = isRunning
        stateLock.unlock()

        playerNode.stop()
        playerNode.reset()
        if running && audioEngine.isRunning {
            playerNode.play()
        }
        onOutputLevel?(0.0)
    }

    func stop() {
        stateLock.lock()
        isRunning = false
        pendingPlaybackBuffers = 0
        pcmAccumulator.removeAll(keepingCapacity: false)
        converter = nil
        lastConverterSourceFormat = nil
        stateLock.unlock()

        playerNode.stop()
        if audioEngine.isRunning {
            audioEngine.inputNode.removeTap(onBus: 0)
            audioEngine.stop()
        }
        try? audioEngine.inputNode.setVoiceProcessingEnabled(false)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func processMicBuffer(_ buffer: AVAudioPCMBuffer) {
        guard buffer.frameLength > 0 else { return }
        stateLock.lock()
        let muted = isMutedFlag
        let running = isRunning
        stateLock.unlock()
        guard running else { return }

        let srcFmt = buffer.format
        guard srcFmt.sampleRate > 0 && srcFmt.channelCount > 0 else { return }

        if muted {
            onMicChunk16k?(Data(), 0.0)
            return
        }

        // Convert to 16 kHz Int16 mono on serial queue to keep the real-time audio callback ultra-fast
        let copiedBuffer: AVAudioPCMBuffer? = {
            guard let copy = AVAudioPCMBuffer(pcmFormat: srcFmt, frameCapacity: buffer.frameLength) else { return nil }
            copy.frameLength = buffer.frameLength
            if let sF = buffer.floatChannelData, let dF = copy.floatChannelData {
                let chCount = Int(srcFmt.channelCount)
                let byteLen = Int(buffer.frameLength) * MemoryLayout<Float>.size
                for ch in 0..<chCount {
                    memcpy(dF[ch], sF[ch], byteLen)
                }
                return copy
            }
            if let sI = buffer.int16ChannelData, let dI = copy.int16ChannelData {
                let chCount = Int(srcFmt.channelCount)
                let byteLen = Int(buffer.frameLength) * MemoryLayout<Int16>.size
                for ch in 0..<chCount {
                    memcpy(dI[ch], sI[ch], byteLen)
                }
                return copy
            }
            return nil
        }()
        guard let workBuffer = copiedBuffer else { return }

        ioQueue.async { [weak self] in
            guard let self else { return }
            self.convertAndEmit(workBuffer)
        }
    }

    private func convertAndEmit(_ srcBuffer: AVAudioPCMBuffer) {
        let srcFmt = srcBuffer.format
        if converter == nil || lastConverterSourceFormat != srcFmt {
            converter = AVAudioConverter(from: srcFmt, to: targetInputFormat)
            lastConverterSourceFormat = srcFmt
        }
        guard let conv = converter else { return }

        let ratio = targetInputFormat.sampleRate / max(srcFmt.sampleRate, 1.0)
        let outFrames = max(AVAudioFrameCount((Double(srcBuffer.frameLength) * ratio).rounded(.up)) + 32, 64)
        guard let outBuf = AVAudioPCMBuffer(pcmFormat: targetInputFormat, frameCapacity: outFrames) else { return }

        var supplied = false
        var convError: NSError? = nil
        let status = conv.convert(to: outBuf, error: &convError) { _, outStatus in
            if supplied {
                outStatus.pointee = .noDataNow
                return nil
            }
            supplied = true
            outStatus.pointee = .haveData
            return srcBuffer
        }
        guard convError == nil, status != .error, outBuf.frameLength > 0,
              let int16Data = outBuf.int16ChannelData else { return }

        let sampleCount = Int(outBuf.frameLength)
        let byteCount = sampleCount * MemoryLayout<Int16>.size
        let ptr = int16Data[0]

        var sumSq: Float = 0.0
        for i in 0..<sampleCount {
            let v = Float(ptr[i]) / 32768.0
            sumSq += v * v
        }
        let rms = min(max(sqrt(sumSq / Float(max(sampleCount, 1))) * 4.5, 0.0), 1.0)
        let chunkData = Data(bytes: ptr, count: byteCount)

        stateLock.lock()
        guard isRunning && !isMutedFlag else {
            stateLock.unlock()
            return
        }
        pcmAccumulator.append(chunkData)
        var emitChunk: Data? = nil
        // Stream ~100 ms frames (3,200 bytes at 16 kHz Int16 mono) for optimal VAD latency
        if pcmAccumulator.count >= 3_200 {
            emitChunk = pcmAccumulator
            pcmAccumulator = Data()
        }
        stateLock.unlock()

        if let payload = emitChunk {
            onMicChunk16k?(payload, rms.isFinite ? rms : 0.0)
        } else {
            onMicChunk16k?(Data(), rms.isFinite ? rms : 0.0)
        }
    }
}

// MARK: - Main Call Controller (Gemini 4 Live Full-Duplex + Automatic Hands-Free Fallback)

@MainActor
final class LiveVoiceCallController: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    @Published var state: LiveVoiceCallState = .idle
    @Published var mode: LiveVoiceCallMode = .geminiLive
    @Published var activeModelName: String = ""
    @Published var isMuted: Bool = false
    @Published var useSpeaker: Bool = true
    @Published var showCaptions: Bool = true
    @Published var inputLevel: Float = 0.0
    @Published var outputLevel: Float = 0.0
    @Published var elapsedSeconds: Int = 0
    @Published var liveUserCaption: String = ""
    @Published var liveAssistantCaption: String = ""
    @Published var transcript: [LiveCallTranscriptEntry] = []
    @Published var recentToolToast: String? = nil
    @Published var selectedVoice: LiveCoachVoicePreset

    private static let voiceDefaultsKey = "improving_live_coach_voice_v1"

    private weak var store: ImprovingStore?
    private let audioIO = LiveAudioDuplexIO()
    private var webSocketTask: URLSessionWebSocketTask?
    private var urlSession: URLSession?
    private var receiveTask: Task<Void, Never>?
    private var callTimerTask: Task<Void, Never>?
    private var muteKeepaliveTask: Task<Void, Never>?
    private var connectTask: Task<Void, Never>?
    private var setupContinuation: CheckedContinuation<Bool, Never>?
    private var activeTurnAppliedActions: [CoachAppliedAction] = []
    private var didPersistTranscript: Bool = false
    private var isEndingCall: Bool = false

    // Hands-Free Turn-by-Turn Fallback (Apple Intelligence / Keyless / WebSocket fallback)
    private let fallbackAudioEngine = AVAudioEngine()
    private let fallbackSpeechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: "es-ES"))
    private var fallbackRecRequest: SFSpeechAudioBufferRecognitionRequest?
    private var fallbackRecTask: SFSpeechRecognitionTask?
    private var fallbackSilenceTimer: Task<Void, Never>?
    private var fallbackReplyTask: Task<Void, Never>?
    private let fallbackSynthesizer = AVSpeechSynthesizer()
    private var fallbackSpokenPulseTask: Task<Void, Never>?
    private var fallbackCurrentDraft: String = ""

    private let hhmmFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm"
        return f
    }()

    override init() {
        let saved = UserDefaults.standard.string(forKey: Self.voiceDefaultsKey)
        self.selectedVoice = saved.flatMap(LiveCoachVoicePreset.init(rawValue:)) ?? .aoede
        super.init()
        fallbackSynthesizer.delegate = self
    }

    var formattedDuration: String {
        let m = elapsedSeconds / 60
        let s = elapsedSeconds % 60
        return String(format: "%02d:%02d", m, s)
    }

    func startCall(store: ImprovingStore) {
        self.store = store
        self.didPersistTranscript = false
        self.isEndingCall = false
        self.transcript = []
        self.liveUserCaption = ""
        self.liveAssistantCaption = ""
        self.recentToolToast = nil
        self.elapsedSeconds = 0
        self.isMuted = false
        self.inputLevel = 0.0
        self.outputLevel = 0.0
        CoachVoiceSynthesizer.shared.stop()
        UIApplication.shared.isIdleTimerDisabled = true

        state = .requestingPermissions
        connectTask?.cancel()
        connectTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let micGranted = await AVAudioApplication.requestRecordPermission()
            guard !Task.isCancelled, !self.isEndingCall else { return }
            guard micGranted else {
                self.state = .error("Necesito permiso de micrófono para hablar contigo. Actívalo en Ajustes.")
                return
            }

            self.startCallTimer()

            let cleanKey = GeminiCoachService.sanitizeApiKey(store.geminiApiKey)
            let canUseGeminiLive = store.coachAIEngine.allowsCloudGemini
                && store.effectiveCloudAIAllowed
                && !cleanKey.isEmpty

            if canUseGeminiLive {
                self.mode = .geminiLive
                self.state = .connecting
                let connected = await self.connectGeminiLive(apiKey: cleanKey, store: store)
                guard !Task.isCancelled, !self.isEndingCall else { return }
                if connected {
                    return
                }
            }

            // Seamless fallback to Hands-Free Turn-by-Turn Voice Call (Apple Intelligence or Cloud)
            await self.startHandsFreeFallback(store: store)
        }
    }

    func selectVoice(_ voice: LiveCoachVoicePreset) {
        guard selectedVoice != voice else { return }
        selectedVoice = voice
        UserDefaults.standard.set(voice.rawValue, forKey: Self.voiceDefaultsKey)
        AppHaptics.selection()

        // If currently on a live Gemini call, reconnect seamlessly with the new voice
        if mode == .geminiLive, let store, !isEndingCall {
            let cleanKey = GeminiCoachService.sanitizeApiKey(store.geminiApiKey)
            guard !cleanKey.isEmpty else { return }
            tearDownGeminiSocketOnly()
            audioIO.stop()
            state = .connecting
            connectTask?.cancel()
            connectTask = Task { @MainActor [weak self] in
                guard let self else { return }
                let ok = await self.connectGeminiLive(apiKey: cleanKey, store: store, skipGreeting: true)
                if !ok && !self.isEndingCall {
                    await self.startHandsFreeFallback(store: store)
                }
            }
        }
    }

    func toggleMute() {
        AppHaptics.selection()
        isMuted.toggle()
        if mode == .geminiLive {
            audioIO.setMuted(isMuted)
            if isMuted {
                inputLevel = 0.0
                if state == .listening { state = .muted }
                sendJson(LiveVoiceCallProtocol.buildAudioStreamEndMessage())
                startMuteKeepalive()
            } else {
                muteKeepaliveTask?.cancel()
                if state == .muted { state = .listening }
            }
        } else {
            if isMuted {
                stopFallbackMicCapture()
                inputLevel = 0.0
                if state == .listening { state = .muted }
            } else {
                if state == .muted {
                    beginFallbackListeningTurn()
                }
            }
        }
    }

    func toggleSpeaker() {
        AppHaptics.selection()
        useSpeaker.toggle()
        if mode == .geminiLive {
            audioIO.setSpeakerOutput(useSpeaker)
        } else {
            let session = AVAudioSession.sharedInstance()
            try? session.overrideOutputAudioPort(useSpeaker ? .speaker : .none)
        }
    }

    func toggleCaptions() {
        AppHaptics.selection()
        withAnimation(.easeInOut(duration: 0.2)) {
            showCaptions.toggle()
        }
    }

    /// Manual barge-in / immediate turn finish button for users in noisy environments.
    func interruptOrAdvanceTurn() {
        AppHaptics.lightImpact()
        if mode == .geminiLive {
            if state == .speaking {
                audioIO.flushPlayback()
                outputLevel = 0.0
                state = isMuted ? .muted : .listening
            } else if state == .listening {
                sendJson(LiveVoiceCallProtocol.buildAudioStreamEndMessage())
            }
        } else {
            if state == .speaking {
                fallbackSynthesizer.stopSpeaking(at: .immediate)
                fallbackSpokenPulseTask?.cancel()
                outputLevel = 0.0
                if !isMuted { beginFallbackListeningTurn() } else { state = .muted }
            } else if state == .listening {
                let draft = fallbackCurrentDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                if !draft.isEmpty {
                    submitFallbackUserTurn(draft)
                }
            }
        }
    }

    func retryCall() {
        guard let store else { return }
        tearDownGeminiSocketOnly()
        audioIO.stop()
        stopFallbackMicCapture()
        if fallbackSynthesizer.isSpeaking {
            fallbackSynthesizer.stopSpeaking(at: .immediate)
        }
        startCall(store: store)
    }

    func endCall() {
        guard !isEndingCall else { return }
        isEndingCall = true

        connectTask?.cancel()
        connectTask = nil
        callTimerTask?.cancel()
        callTimerTask = nil
        muteKeepaliveTask?.cancel()
        muteKeepaliveTask = nil
        fallbackSilenceTimer?.cancel()
        fallbackSilenceTimer = nil
        fallbackReplyTask?.cancel()
        fallbackReplyTask = nil
        fallbackSpokenPulseTask?.cancel()
        fallbackSpokenPulseTask = nil

        flushPendingCaptionsToTranscript()
        tearDownGeminiSocketOnly()
        audioIO.stop()
        stopFallbackMicCapture()
        if fallbackSynthesizer.isSpeaking {
            fallbackSynthesizer.stopSpeaking(at: .immediate)
        }

        UIApplication.shared.isIdleTimerDisabled = false
        inputLevel = 0.0
        outputLevel = 0.0
        state = .ended

        let hasMeaningfulContent = transcript.contains { $0.isUser || !$0.appliedActions.isEmpty }
        if !didPersistTranscript, let store, hasMeaningfulContent {
            didPersistTranscript = true
            store.appendLiveCallTranscriptToChat(
                entries: transcript,
                modeLabel: activeModelName.isEmpty ? mode.rawValue : "\(mode.shortBadge) · \(activeModelName)",
                durationSeconds: elapsedSeconds
            )
        }
    }

    // MARK: - Tier 1: Gemini Live API (`BidiGenerateContent` v1beta)

    private func connectGeminiLive(
        apiKey: String,
        store: ImprovingStore,
        skipGreeting: Bool = false
    ) async -> Bool {
        guard let wsURL = LiveVoiceCallProtocol.buildWebSocketURL(apiKey: apiKey) else {
            return false
        }
        let candidates = await GeminiCoachService.shared.resolveLiveAudioModels(apiKey: apiKey)
        guard !Task.isCancelled, !isEndingCall, !candidates.isEmpty else { return false }

        let systemPrompt = buildLiveVoiceSystemPrompt(store: store)

        // Try each discovered/fallback Live model (first with full 21 tools; if rejected, retry clean audio-only)
        for model in candidates.prefix(4) {
            if Task.isCancelled || isEndingCall { return false }
            let toolAttempts = [true, false]
            for includeTools in toolAttempts {
                if Task.isCancelled || isEndingCall { return false }
                let setupOk = await openAndSetupWebSocket(
                    url: wsURL,
                    model: model,
                    systemPrompt: systemPrompt,
                    includeTools: includeTools
                )
                if setupOk {
                    activeModelName = model
                    do {
                        try startDuplexAudioBridge()
                    } catch {
                        tearDownGeminiSocketOnly()
                        return false
                    }
                    state = .listening
                    if !skipGreeting {
                        let firstName = store.redactPIIFromAI ? "" : store.userProfile.displayFirstName
                        let greet = firstName.isEmpty
                            ? "Saluda brevemente al usuario en 1 frase corta y natural en español y pregúntale en qué le puedes ayudar hoy."
                            : "Saluda brevemente a \(firstName) en 1 frase corta y natural en español y pregúntale en qué le puedes ayudar hoy."
                        sendJson(LiveVoiceCallProtocol.buildClientGreetingMessage(prompt: greet))
                    }
                    return true
                }
                tearDownGeminiSocketOnly()
            }
        }
        return false
    }

    private func openAndSetupWebSocket(
        url: URL,
        model: String,
        systemPrompt: String,
        includeTools: Bool
    ) async -> Bool {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 15
        cfg.timeoutIntervalForResource = 900
        let session = URLSession(configuration: cfg)
        let ws = session.webSocketTask(with: url)
        self.urlSession = session
        self.webSocketTask = ws
        ws.resume()

        let setupPayload = LiveVoiceCallProtocol.buildSetupMessage(
            model: model,
            voiceName: selectedVoice.rawValue,
            systemInstruction: systemPrompt,
            includeTools: includeTools
        )
        guard let setupData = try? JSONSerialization.data(withJSONObject: setupPayload, options: []),
              let setupText = String(data: setupData, encoding: .utf8) else {
            return false
        }

        do {
            try await ws.send(.string(setupText))
        } catch {
            return false
        }

        // Start receive loop and await setupComplete with an 8-second timeout
        let ready: Bool = await withCheckedContinuation { continuation in
            self.setupContinuation = continuation
            self.receiveTask = Task { @MainActor [weak self] in
                await self?.runWebSocketReceiveLoop(ws: ws)
            }
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 8_000_000_000)
                if let pending = self?.setupContinuation {
                    self?.setupContinuation = nil
                    pending.resume(returning: false)
                }
            }
        }
        return ready
    }

    private func runWebSocketReceiveLoop(ws: URLSessionWebSocketTask) async {
        while !Task.isCancelled && !isEndingCall {
            do {
                let message = try await ws.receive()
                let rawData: Data?
                switch message {
                case .string(let txt):
                    rawData = Data(txt.utf8)
                case .data(let d):
                    rawData = d
                @unknown default:
                    rawData = nil
                }
                guard let data = rawData,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    continue
                }
                await handleLiveServerMessage(json)
            } catch {
                if let pending = setupContinuation {
                    setupContinuation = nil
                    pending.resume(returning: false)
                } else if !isEndingCall && mode == .geminiLive {
                    // Connection dropped mid-call: transparently switch to hands-free fallback so conversation continues
                    audioIO.stop()
                    tearDownGeminiSocketOnly()
                    if let store {
                        showTransientToast("Reconectando en modo manos libres…")
                        await startHandsFreeFallback(store: store)
                    } else {
                        state = .error("Se perdió la conexión de voz.")
                    }
                }
                return
            }
        }
    }

    private func handleLiveServerMessage(_ json: [String: Any]) async {
        let event = LiveVoiceCallProtocol.parseServerEvent(from: json)

        if event.setupComplete {
            if let pending = setupContinuation {
                setupContinuation = nil
                pending.resume(returning: true)
            }
        }

        if let timeLeft = event.goAwayTimeLeft {
            showTransientToast("Sesión próxima a renovarse (\(timeLeft))")
        }

        if event.interrupted {
            audioIO.flushPlayback()
            outputLevel = 0.0
            commitAssistantCaptionIfNeeded()
            state = isMuted ? .muted : .listening
        }

        if let userChunk = event.inputTranscriptDelta {
            if !liveAssistantCaption.isEmpty && state != .speaking {
                commitAssistantCaptionIfNeeded()
            }
            liveUserCaption = appendTranscriptPiece(current: liveUserCaption, incoming: userChunk)
        }

        if !event.audioChunks24k.isEmpty {
            if !liveUserCaption.isEmpty {
                commitUserCaptionIfNeeded()
            }
            if state != .speaking {
                state = .speaking
            }
            for chunk in event.audioChunks24k {
                audioIO.enqueuePlaybackPcm24k(chunk)
            }
        }

        if let aiChunk = event.outputTranscriptDelta {
            if !liveUserCaption.isEmpty {
                commitUserCaptionIfNeeded()
            }
            liveAssistantCaption = appendTranscriptPiece(current: liveAssistantCaption, incoming: aiChunk)
        }

        if !event.toolCalls.isEmpty {
            if !liveUserCaption.isEmpty {
                commitUserCaptionIfNeeded()
            }
            for call in event.toolCalls {
                let statusLabel = LiveVoiceCallProtocol.humanToolStatusLabel(for: call.name)
                state = .executingTool(statusLabel)
                showTransientToast(statusLabel)

                var responseDict: [String: Any] = ["ok": false, "error": "store_unavailable"]
                if let store {
                    let exec = await store.executeCoachToolCallAsync(
                        name: call.name,
                        argsJson: call.argsJson,
                        attachedPhotoFilename: nil
                    )
                    let d = Data(exec.responseJson.utf8)
                    if let parsed = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
                        responseDict = parsed
                    } else {
                        responseDict = ["ok": true, "result": exec.responseJson]
                    }
                    if let act = exec.appliedAction {
                        activeTurnAppliedActions.append(act)
                        AppHaptics.mediumImpact()
                        store.publishWidgetSnapshot(triggerReload: true, forceReload: false)
                        showTransientToast("✓ \(act.title)")
                    }
                }
                let replyMsg = LiveVoiceCallProtocol.buildToolResponseMessage(
                    id: call.id,
                    name: call.name,
                    responseDict: responseDict
                )
                sendJson(replyMsg)
            }
            if state != .speaking {
                state = .thinking
            }
        }

        if event.turnComplete {
            commitUserCaptionIfNeeded()
            commitAssistantCaptionIfNeeded()
            if outputLevel <= 0.02 {
                state = isMuted ? .muted : .listening
            }
        }
    }

    private func startDuplexAudioBridge() throws {
        audioIO.onMicChunk16k = { [weak self] pcmChunk, rms in
            Task { @MainActor [weak self] in
                guard let self, !self.isEndingCall else { return }
                let target = self.isMuted ? Float(0.0) : rms
                self.inputLevel = self.inputLevel * 0.42 + target * 0.58
                if !pcmChunk.isEmpty && !self.isMuted {
                    self.sendJson(LiveVoiceCallProtocol.buildRealtimeAudioMessage(pcm16kData: pcmChunk))
                }
            }
        }
        audioIO.onOutputLevel = { [weak self] rms in
            Task { @MainActor [weak self] in
                guard let self, !self.isEndingCall else { return }
                self.outputLevel = rms == 0 ? 0.0 : (self.outputLevel * 0.35 + rms * 0.65)
            }
        }
        audioIO.onPlaybackDrained = { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, !self.isEndingCall else { return }
                self.outputLevel = 0.0
                if self.state == .speaking {
                    self.state = self.isMuted ? .muted : .listening
                }
            }
        }
        try audioIO.start(useSpeaker: useSpeaker)
    }

    private func sendJson(_ payload: [String: Any]) {
        guard let ws = webSocketTask,
              let data = try? JSONSerialization.data(withJSONObject: payload, options: []),
              let text = String(data: data, encoding: .utf8) else {
            return
        }
        ws.send(.string(text)) { _ in }
    }

    private func startMuteKeepalive() {
        muteKeepaliveTask?.cancel()
        muteKeepaliveTask = Task { @MainActor [weak self] in
            let silent40ms = Data(count: 1_280) // 40 ms of silent 16kHz 16-bit mono PCM prevents 120s idle close
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 50_000_000_000)
                guard let self, self.isMuted, !self.isEndingCall, self.mode == .geminiLive else { return }
                self.sendJson(LiveVoiceCallProtocol.buildRealtimeAudioMessage(pcm16kData: silent40ms))
            }
        }
    }

    private func tearDownGeminiSocketOnly() {
        if let pending = setupContinuation {
            setupContinuation = nil
            pending.resume(returning: false)
        }
        receiveTask?.cancel()
        receiveTask = nil
        muteKeepaliveTask?.cancel()
        muteKeepaliveTask = nil
        webSocketTask?.cancel(with: .normalClosure, reason: nil)
        webSocketTask = nil
        urlSession?.invalidateAndCancel()
        urlSession = nil
    }

    // MARK: - Tier 2: Automatic Hands-Free Turn-by-Turn Fallback (Apple Intelligence / Keyless / Offline WS)

    private func startHandsFreeFallback(store: ImprovingStore) async {
        mode = (store.coachAIEngine == .appleIntelligence && AppleIntelligenceCoachService.isAvailableNow)
            ? .appleIntelligenceHandsFree
            : .handsFreeTurnBased
        activeModelName = (mode == .appleIntelligenceHandsFree) ? "Apple Intelligence" : "Voz iOS"

        let speechAuth = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
        guard !Task.isCancelled, !isEndingCall else { return }
        guard speechAuth else {
            state = .error("Activa el Reconocimiento de voz en Ajustes para usar la llamada en modo manos libres.")
            return
        }

        let name = store.redactPIIFromAI ? "" : store.userProfile.displayFirstName
        let opener = name.isEmpty
            ? "Hola, te escucho. ¿En qué te ayudo hoy?"
            : "Hola \(name), te escucho. ¿En qué te ayudo hoy?"
        liveAssistantCaption = opener
        speakFallbackText(opener)
    }

    private func beginFallbackListeningTurn() {
        guard !isEndingCall, !isMuted else {
            state = .muted
            return
        }
        stopFallbackMicCapture()
        guard let recognizer = fallbackSpeechRecognizer, recognizer.isAvailable else {
            state = .error("El dictado en español no está disponible ahora mismo.")
            return
        }

        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker, .allowBluetooth, .duckOthers])
            try session.setActive(true, options: [])
            if !useSpeaker { try? session.overrideOutputAudioPort(.none) }
        } catch {
            state = .error("No se pudo activar el micrófono.")
            return
        }

        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        self.fallbackRecRequest = req
        self.fallbackCurrentDraft = ""
        self.liveUserCaption = ""

        let inputNode = fallbackAudioEngine.inputNode
        inputNode.removeTap(onBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: nil) { [weak self] buffer, _ in
            req.append(buffer)
            guard let self, let ch = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return }
            let n = Int(buffer.frameLength)
            var sumSq: Float = 0.0
            for i in 0..<n { sumSq += ch[i] * ch[i] }
            let rms = min(max(sqrt(sumSq / Float(max(n, 1))) * 5.0, 0.0), 1.0)
            Task { @MainActor [weak self] in
                guard let self, self.state == .listening else { return }
                self.inputLevel = rms.isFinite ? rms : 0.0
            }
        }

        fallbackAudioEngine.prepare()
        do {
            try fallbackAudioEngine.start()
        } catch {
            inputNode.removeTap(onBus: 0)
            state = .error("No se pudo iniciar la captura de audio.")
            return
        }

        state = .listening
        fallbackRecTask = recognizer.recognitionTask(with: req) { [weak self] result, error in
            Task { @MainActor [weak self] in
                guard let self, !self.isEndingCall, self.state == .listening else { return }
                if let r = result {
                    let spoken = r.bestTranscription.formattedString.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !spoken.isEmpty {
                        self.fallbackCurrentDraft = spoken
                        self.liveUserCaption = spoken
                        self.scheduleFallbackAutoSubmit(expectedText: spoken)
                    }
                    if r.isFinal && !spoken.isEmpty {
                        self.submitFallbackUserTurn(spoken)
                    }
                } else if error != nil {
                    let draft = self.fallbackCurrentDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !draft.isEmpty {
                        self.submitFallbackUserTurn(draft)
                    } else if !self.isMuted && !self.isEndingCall {
                        try? await Task.sleep(nanoseconds: 450_000_000)
                        if self.state == .listening && !self.isEndingCall {
                            self.beginFallbackListeningTurn()
                        }
                    }
                }
            }
        }
    }

    private func scheduleFallbackAutoSubmit(expectedText: String) {
        fallbackSilenceTimer?.cancel()
        fallbackSilenceTimer = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_550_000_000)
            guard let self, !Task.isCancelled, self.state == .listening else { return }
            let current = self.fallbackCurrentDraft.trimmingCharacters(in: .whitespacesAndNewlines)
            if !current.isEmpty && current == expectedText {
                self.submitFallbackUserTurn(current)
            }
        }
    }

    private func submitFallbackUserTurn(_ spokenText: String) {
        fallbackSilenceTimer?.cancel()
        stopFallbackMicCapture()
        inputLevel = 0.0
        liveUserCaption = spokenText
        commitUserCaptionIfNeeded()
        state = .thinking

        guard let store else { return }
        let ctx = store.buildBiometricContextJson()
        let historyMsgs: [CoachChatMessage] = transcript.suffix(12).map { item in
            CoachChatMessage(id: item.id, isUser: item.isUser, text: item.text, timestampLabel: item.timestampLabel, isSuggestionChip: false)
        }
        let tone = store.coachPersonalityTone
        let gMode = store.globalGoalMode
        let dateIso = store.selectedDateIso
        let userName = store.redactPIIFromAI ? "Usuario" : store.userProfile.userName
        let memories = store.redactPIIFromAI ? [] : CoachConsciousnessEngine.formatCompactDigestForPrompt(
            memories: store.coachMemories,
            episodes: store.coachEpisodes,
            query: spokenText,
            section: nil,
            maxMemories: 6
        )
        let missing = store.dataAvailability.missingCategoryNames
        let engine = store.coachAIEngine
        let key = store.geminiApiKey
        let model = store.selectedGeminiModel
        let allowCloud = store.effectiveCloudAIAllowed
        let allowKeyless = engine.allowsCloudGemini && store.allowKeylessAIFallback

        let voiceScopedPrompt = "[Modo llamada de voz en vivo: responde en español natural, directo y conversacional en 2–4 frases cortas sin markdown, asteriscos ni listas largas.]\n\(spokenText)"

        fallbackReplyTask?.cancel()
        fallbackReplyTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let executor: @Sendable (String, String) async -> (responseJson: String, appliedAction: CoachAppliedAction?) = { [weak self, weak store] toolName, argsJson in
                guard let store else { return ("{\"ok\":false}", nil) }
                await MainActor.run {
                    let lbl = LiveVoiceCallProtocol.humanToolStatusLabel(for: toolName)
                    self?.state = .executingTool(lbl)
                    self?.showTransientToast(lbl)
                }
                let res = await store.executeCoachToolCallAsync(name: toolName, argsJson: argsJson, attachedPhotoFilename: nil)
                if let act = res.appliedAction {
                    await MainActor.run {
                        self?.activeTurnAppliedActions.append(act)
                        AppHaptics.mediumImpact()
                        store.publishWidgetSnapshot(triggerReload: true, forceReload: false)
                        self?.showTransientToast("✓ \(act.title)")
                    }
                }
                return res
            }

            let replyText: String
            if engine == .appleIntelligence,
               let appleRes = await AppleIntelligenceCoachService.shared.askOnDeviceCoach(
                   prompt: voiceScopedPrompt,
                   fullContextJson: ctx.json,
                   history: historyMsgs,
                   userName: userName,
                   tone: tone,
                   detailLevel: .breve,
                   memoryNotes: memories,
                   goalMode: gMode,
                   dateIso: dateIso,
                   actionExecutor: executor
               ) {
                replyText = appleRes.text
            } else {
                let res = await GeminiCoachService.shared.askLiveCoach(
                    prompt: voiceScopedPrompt,
                    apiKey: key,
                    selectedModel: model,
                    userName: userName,
                    currentDate: Date(),
                    biometricContextJson: ctx.json,
                    availableHighlights: ctx.highlights,
                    missingCategories: missing,
                    history: historyMsgs,
                    jpegImageData: nil,
                    allowCloudAI: allowCloud,
                    allowKeylessFallback: allowKeyless,
                    tone: tone,
                    detailLevel: .breve,
                    actionExecutor: executor
                )
                replyText = res.text
            }

            guard !Task.isCancelled, !self.isEndingCall else { return }
            let cleanSpoken = Self.stripMarkdownForSpeech(replyText)
            self.liveAssistantCaption = cleanSpoken
            self.commitAssistantCaptionIfNeeded()
            self.speakFallbackText(cleanSpoken)
        }
    }

    private func speakFallbackText(_ text: String) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, !isEndingCall else {
            if !isMuted { beginFallbackListeningTurn() } else { state = .muted }
            return
        }
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playAndRecord, mode: .spokenAudio, options: [.defaultToSpeaker, .allowBluetooth, .duckOthers])
        try? session.setActive(true)
        if !useSpeaker { try? session.overrideOutputAudioPort(.none) }

        if fallbackSynthesizer.isSpeaking {
            fallbackSynthesizer.stopSpeaking(at: .immediate)
        }
        let utterance = AVSpeechUtterance(string: clean)
        utterance.voice = Self.bestSpanishVoice()
        utterance.rate = 0.52
        utterance.pitchMultiplier = 1.0
        state = .speaking
        startFallbackSpokenPulse()
        fallbackSynthesizer.speak(utterance)
    }

    private func startFallbackSpokenPulse() {
        fallbackSpokenPulseTask?.cancel()
        fallbackSpokenPulseTask = Task { @MainActor [weak self] in
            var phase = 0.0
            while !Task.isCancelled {
                guard let self, self.state == .speaking else { return }
                phase += 0.35
                let wave = Float(0.32 + 0.28 * abs(sin(phase)) + 0.14 * abs(cos(phase * 1.7)))
                self.outputLevel = wave
                try? await Task.sleep(nanoseconds: 70_000_000)
            }
        }
    }

    private func stopFallbackMicCapture() {
        fallbackSilenceTimer?.cancel()
        fallbackSilenceTimer = nil
        if fallbackAudioEngine.isRunning {
            fallbackAudioEngine.stop()
            fallbackAudioEngine.inputNode.removeTap(onBus: 0)
        }
        fallbackRecRequest?.endAudio()
        fallbackRecRequest = nil
        fallbackRecTask?.cancel()
        fallbackRecTask = nil
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in
            guard let self, !self.isEndingCall else { return }
            self.fallbackSpokenPulseTask?.cancel()
            self.outputLevel = 0.0
            if self.mode != .geminiLive {
                if self.isMuted {
                    self.state = .muted
                } else {
                    self.beginFallbackListeningTurn()
                }
            }
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.fallbackSpokenPulseTask?.cancel()
            self.outputLevel = 0.0
        }
    }

    // MARK: - Helpers

    private func startCallTimer() {
        callTimerTask?.cancel()
        callTimerTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard let self, !self.isEndingCall else { return }
                self.elapsedSeconds += 1
            }
        }
    }

    private func showTransientToast(_ text: String) {
        recentToolToast = text
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 3_600_000_000)
            if self?.recentToolToast == text {
                withAnimation(.easeOut(duration: 0.25)) {
                    self?.recentToolToast = nil
                }
            }
        }
    }

    private func appendTranscriptPiece(current: String, incoming: String) -> String {
        if current.isEmpty { return incoming }
        if incoming.hasPrefix(current) { return incoming }
        let needsSpace = !current.hasSuffix(" ")
            && !incoming.hasPrefix(" ")
            && ![",", ".", "!", "?", ";", ":"].contains(where: { incoming.hasPrefix($0) })
        return needsSpace ? (current + " " + incoming) : (current + incoming)
    }

    private func commitUserCaptionIfNeeded() {
        let trimmed = liveUserCaption.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let ts = hhmmFormatter.string(from: Date())
        transcript.append(LiveCallTranscriptEntry(id: UUID().uuidString, isUser: true, text: trimmed, timestampLabel: ts))
        liveUserCaption = ""
    }

    private func commitAssistantCaptionIfNeeded() {
        let trimmed = liveAssistantCaption.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty || !activeTurnAppliedActions.isEmpty else { return }
        let ts = hhmmFormatter.string(from: Date())
        let body = trimmed.isEmpty ? "Cambios aplicados en tu app durante la llamada." : trimmed
        transcript.append(
            LiveCallTranscriptEntry(
                id: UUID().uuidString,
                isUser: false,
                text: body,
                timestampLabel: ts,
                appliedActions: activeTurnAppliedActions
            )
        )
        liveAssistantCaption = ""
        activeTurnAppliedActions = []
    }

    private func flushPendingCaptionsToTranscript() {
        commitUserCaptionIfNeeded()
        commitAssistantCaptionIfNeeded()
    }

    private func buildLiveVoiceSystemPrompt(store: ImprovingStore) -> String {
        let ctx = store.buildBiometricContextJson()
        let firstName = store.redactPIIFromAI ? "Usuario" : (store.userProfile.displayFirstName.isEmpty ? "Usuario" : store.userProfile.displayFirstName)
        let memories = store.redactPIIFromAI ? [] : CoachConsciousnessEngine.formatCompactDigestForPrompt(
            memories: store.coachMemories,
            episodes: store.coachEpisodes,
            query: "llamada voz entrenamiento sueño recuperación agenda",
            section: nil,
            maxMemories: 8
        )
        let memBlock = memories.isEmpty ? "Sin recuerdos guardados." : memories.joined(separator: "\n")
        return """
        Eres Improving IA en una LLAMADA DE VOZ EN DIRECTO en español con \(firstName).
        Estilo obligatorio de llamada real (como ChatGPT Voice / Gemini Live):
        - Habla como un coach personal humano, cercano, ágil y natural en español de España (tuteo).
        - Respuestas CORTAS y conversacionales (normalmente 1 a 3 frases; si el usuario pide detalle técnico o un plan, explica con claridad pero en bloques hablados fáciles de escuchar, nunca recites JSON ni asteriscos).
        - Usa SIEMPRE los datos biométricos reales de abajo. Si un dato dice NO_DISPONIBLE o PENDIENTE_REGISTRO_SUENO, dilo con honestidad sin inventar cifras.
        - Tono elegido: \(store.coachPersonalityTone.rawValue). Objetivo global: \(store.globalGoalMode.rawValue). Fecha seleccionada: \(store.selectedDateIso).
        - Puedes ejecutar herramientas reales en directo durante la llamada: crear, editar o borrar entrenamientos (con ejercicios, series, músculos y FC real de su reloj/WHOOP), registrar comidas, hidratación, hábitos, alarmas, calendario o ajustar cualquier opción de la app. Confirma brevemente en voz alta cuando termines la acción.

        MEMORIA PERSISTENTE DEL USUARIO:
        \(memBlock)

        DATOS BIOMÉTRICOS Y CONTEXTO REAL DE HOY (JSON):
        \(ctx.json)
        """
    }

    private static func bestSpanishVoice() -> AVSpeechSynthesisVoice? {
        let spanish = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.lowercased().hasPrefix("es") }
        let sorted = spanish.sorted { a, b in
            let aEsES = a.language.lowercased() == "es-es" ? 1 : 0
            let bEsES = b.language.lowercased() == "es-es" ? 1 : 0
            if a.quality.rawValue != b.quality.rawValue {
                return a.quality.rawValue > b.quality.rawValue
            }
            return aEsES > bEsES
        }
        return sorted.first ?? AVSpeechSynthesisVoice(language: "es-ES")
    }

    private static func stripMarkdownForSpeech(_ raw: String) -> String {
        var s = raw
        s = s.replacingOccurrences(of: "**", with: "")
        s = s.replacingOccurrences(of: "__", with: "")
        s = s.replacingOccurrences(of: "`", with: "")
        s = s.replacingOccurrences(of: "### ", with: "")
        s = s.replacingOccurrences(of: "## ", with: "")
        s = s.replacingOccurrences(of: "# ", with: "")
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
