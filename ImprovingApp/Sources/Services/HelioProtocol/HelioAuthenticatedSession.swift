import Foundation

/// Minimal `@MainActor` FIFO async lock serializing all TX writes on `0x0016` so `performPostAuthSetup`,
/// `historySyncTask`, keep-alive PONG, live HR keep-alive, battery polls, and wrist vibration NEVER interleave
/// chunks or corrupt `txCounter` / encrypted ACKs.
@MainActor
final class HelioAsyncLock {
    private var locked: Bool = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func withLock<T>(_ body: () async throws -> T) async rethrows -> T {
        if locked {
            await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
                waiters.append(cont)
            }
        } else {
            locked = true
        }
        defer {
            if !waiters.isEmpty {
                let next = waiters.removeFirst()
                next.resume()
            } else {
                locked = false
            }
        }
        return try await body()
    }
}

/// Minimal `@MainActor` bounded FIFO async queue with deterministic timeout and cancellation safety.
/// Guarantees zero dropped early CoreBluetooth replies and zero dangling continuations.
@MainActor
final class HelioAsyncQueue<Element: Sendable> {
    private var buffer: [Element] = []
    private var waiter: CheckedContinuation<Element?, Never>?
    private var waiterToken: UInt64 = 0
    private let maxBuffer: Int

    init(maxBuffer: Int = 512) {
        self.maxBuffer = maxBuffer
    }

    func push(_ item: Element) {
        if let w = waiter {
            waiter = nil
            waiterToken &+= 1
            w.resume(returning: item)
            return
        }
        if buffer.count >= maxBuffer {
            buffer.removeFirst()
        }
        buffer.append(item)
    }

    func drain() {
        buffer.removeAll(keepingCapacity: true)
    }

    func cancelWaiter() {
        if let w = waiter {
            waiter = nil
            waiterToken &+= 1
            w.resume(returning: nil)
        }
    }

    private func cancelWaiterIfMatching(_ token: UInt64) {
        guard waiterToken == token, let w = waiter else { return }
        waiter = nil
        waiterToken &+= 1
        w.resume(returning: nil)
    }

    func next(timeoutSeconds: Double) async -> Element? {
        if !buffer.isEmpty {
            return buffer.removeFirst()
        }
        if Task.isCancelled { return nil }
        if let prev = waiter {
            waiter = nil
            waiterToken &+= 1
            prev.resume(returning: nil)
        }
        waiterToken &+= 1
        let myToken = waiterToken
        return await withTaskCancellationHandler {
            await withCheckedContinuation { cont in
                if Task.isCancelled {
                    cont.resume(returning: nil)
                    return
                }
                self.waiter = cont
                let ns = UInt64(max(timeoutSeconds, 0.05) * 1_000_000_000)
                Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: ns)
                    self?.cancelWaiterIfMatching(myToken)
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.cancelWaiterIfMatching(myToken)
            }
        }
    }

    func popBuffered() -> Element? {
        guard !buffer.isEmpty else { return nil }
        return buffer.removeFirst()
    }
}

/// Authenticated Zepp OS v2 (`0xFEE0`: `0016` / `0017` / `0005`) session controller for Amazfit Helio Strap (A2445).
///
/// Manages:
/// - Version query (`0x01` → `0x02`), service list discovery (`0x0000`), NIST B-163 ECDH + AES-128 auth (`0x0082`)
/// - Serialized TX via FIFO `HelioAsyncLock` (zero chunk interleaving or `txCounter` races)
/// - Automatic keep-alive PONG (`0x0015`), MTU upgrade, Time Sync (`0x0047`), Battery (`0x0029`), Realtime Steps (`0x0016`)
/// - Authenticated Live HR fallback (`0x001D` + `0x0048`) when standard `0x180D` is inactive
/// - Direct physical wrist motor vibration (`0x0018` MotorVibrate / `0x001A` FindDevice)
/// - Full GDSP historical data sync (`0x004B` + `0005`): Sleep Stages, dense HRV RMSSD/SDNN, Stress, SpO₂, Resp Rate, Skin Temp, RHR, Activity
@MainActor
final class HelioAuthenticatedSession {
    enum SessionError: Error, LocalizedError {
        case disconnected
        case timeout(String)
        case protocolError(String)

        var errorDescription: String? {
            switch self {
            case .disconnected: return "Sesión BLE cerrada"
            case .timeout(let msg): return "Tiempo agotado: \(msg)"
            case .protocolError(let msg): return msg
            }
        }
    }

    // CoreBluetooth write closures supplied by HelioStrapBLEReader
    var writeControl0016: (([UInt8]) -> Void)?
    var writeData0017: (([UInt8]) -> Void)?
    var maxBleWriteLength: (() -> Int)?
    var isStandardHrNotifying: (() -> Bool)?
    var userProfilePayloadProvider: (() -> [UInt8]?)?
    var savedCursorsProvider: (() -> [UInt8: Int64])?

    // Outbound telemetry & sync callbacks
    var onAuthenticated: (() -> Void)?
    var onAuthRejected: ((String, Bool) -> Void)? // (message, isPermanentKeyError)
    var onSupportsMotorVibrateChanged: ((Bool) -> Void)?
    var onBattery: ((Int, Bool?) -> Void)?
    var onLiveHr: ((Int) -> Void)?
    var onRealtimeSteps: ((HelioStepTotals) -> Void)?
    var onSyncStateChanged: ((Bool, String?) -> Void)?
    var onHistoryBundleReady: ((HelioDirectSyncBundle) -> Void)?
    var onDeviceFeatures: ((HelioDeviceFeatures) -> Void)?
    var onHealthSettingsChanged: ((HelioHealthSettingsSnapshot) -> Void)?
    var onNativeAlarmsChanged: (([HelioAlarm]) -> Void)?
    var onSleepStateChanged: ((Bool) -> Void)?
    var onHealthAlert: ((HelioHealthAlert) -> Void)?
    var onDataAvailablePush: ((UInt8) -> Void)?
    var onStrapReadiness: (([HelioStrapReadiness]) -> Void)?
    var onPaiRecords: (([HelioPaiRecord]) -> Void)?
    var onSportSessionPush: ((HelioSportSessionCodec.Push) -> Void)?
    var onLog: ((String) -> Void)?

    private(set) var isAuthenticated: Bool = false
    private(set) var isPostAuthReady: Bool = false
    private(set) var isSyncingHistory: Bool = false
    private(set) var supportsMotorVibrate: Bool = false
    private(set) var lastDirectSyncDate: Date? = nil
    private(set) var deviceFeatures: HelioDeviceFeatures? = nil
    private(set) var nativeAlarms: [HelioAlarm] = []
    private(set) var healthSettingsSnapshot = HelioHealthSettingsSnapshot()
    private var settingsProtocolVersion: Int? = nil
    private var healthSettingsGroup: HelioSettingsGroup? = nil
    private var generalSettingsGroup: HelioSettingsGroup? = nil
    private var deviceInfoSettingsGroup: HelioSettingsGroup? = nil
    private var alarmCapabilities: HelioAlarmCapabilities? = nil
    private var sportCapabilities: HelioSportSessionCodec.Capabilities? = nil
    private var findDeviceInitializedThisLink: Bool = false
    private var channelLiveHrActive: Bool = false

    private var payloadMtu: Int = 20
    private var nextSessionId: UInt8 = 0
    private var channelVersion: HelioChannelVersion? = nil
    private var serviceList = HelioServiceList(endpoints: [:])
    private var cipher: HelioChannelCipher? = nil
    private var awaitEncryptedAcks: Bool = true
    private var consecutiveAckTimeouts: Int = 0
    private var stopped: Bool = false
    private var hasGdspDataCharacteristic: Bool = true

    private let txLock = HelioAsyncLock()
    private let control0016Queue = HelioAsyncQueue<[UInt8]>(maxBuffer: 128)
    private let gdspData0005Queue = HelioAsyncQueue<[UInt8]>(maxBuffer: 2048)
    private var endpointQueues: [UInt16: HelioAsyncQueue<[UInt8]>] = [:]
    private var reassembler: HelioChunkReassembler?

    private var handshakeTask: Task<Void, Never>?
    private var historySyncTask: Task<Void, Never>?
    private var liveHrKeepAliveTask: Task<Void, Never>?
    private var findDeviceStopTask: Task<Void, Never>?
    private var sportPauseKeepAliveTask: Task<Void, Never>?
    private var dataAvailableDebounceTask: Task<Void, Never>?

    init() {
        setupReassembler()
    }

    private func setupReassembler() {
        let r = HelioChunkReassembler(
            isKnownEndpoint: { [weak self] ep in
                MainActor.assumeIsolated {
                    guard let self else { return false }
                    return ep == HelioEndpoint.services
                        || ep == HelioEndpoint.auth
                        || ep == HelioEndpoint.connect
                        || self.serviceList.has(ep)
                }
            },
            decrypt: { [weak self] sid, raw, plainLen in
                try MainActor.assumeIsolated {
                    guard let self, let c = self.cipher else {
                        throw SessionError.protocolError("Mensaje cifrado recibido antes de autenticar")
                    }
                    return try c.decrypt(sessionId: sid, cipher: raw, plainLength: plainLen)
                }
            },
            onMessage: { [weak self] msg in
                MainActor.assumeIsolated {
                    self?.handleReassembledMessage(msg)
                }
            }
        )
        r.onDecryptFailure = { [weak self] err in
            MainActor.assumeIsolated {
                self?.onLog?("⚠ Paquete cifrado Helio descartado: \(err.localizedDescription)")
            }
        }
        self.reassembler = r
    }

    private func queue(for endpoint: UInt16) -> HelioAsyncQueue<[UInt8]> {
        if let q = endpointQueues[endpoint] { return q }
        let q = HelioAsyncQueue<[UInt8]>(maxBuffer: 256)
        endpointQueues[endpoint] = q
        return q
    }

    // MARK: - Inbound CoreBluetooth Notifications

    func onControl0016Notification(_ bytes: [UInt8]) {
        guard !stopped, !bytes.isEmpty else { return }
        control0016Queue.push(bytes)
    }

    func onData0017Notification(_ bytes: [UInt8]) {
        guard !stopped, !bytes.isEmpty else { return }
        if let ack = reassembler?.accept(bytes) {
            writeData0017?(ack)
        }
    }

    func onGdspData0005Notification(_ bytes: [UInt8]) {
        guard !stopped, !bytes.isEmpty else { return }
        gdspData0005Queue.push(bytes)
    }

    private func handleReassembledMessage(_ msg: HelioChannelMessage) {
        // Unsolicited strap keep-alive PING on 0x0015 -> immediate PONG serialized via txLock
        if msg.endpoint == HelioEndpoint.connect, msg.payload.first == HelioConnectCodec.ping.first {
            Task { @MainActor [weak self] in
                try? await self?.send(endpoint: HelioEndpoint.connect, payload: HelioConnectCodec.pong, wantReply: false)
            }
            return
        }
        // Unsolicited service list updates on 0x0000
        if msg.endpoint == HelioEndpoint.services, let updated = serviceList.applyingChange(msg.payload) {
            serviceList = updated
            let nowSupportsVib = serviceList.has(HelioEndpoint.motorVibrate) || serviceList.has(HelioEndpoint.findDevice)
            if nowSupportsVib != supportsMotorVibrate {
                supportsMotorVibrate = nowSupportsVib
                onSupportsMotorVibrateChanged?(nowSupportsVib)
            }
            return
        }
        // Unsolicited live HR push on 0x0048
        if msg.endpoint == HelioEndpoint.heartRate, let bpm = HelioChannelLiveHrCodec.parsePush(msg.payload) {
            onLiveHr?(bpm)
            return
        }
        // Unsolicited battery push on 0x0029
        if msg.endpoint == HelioEndpoint.battery, let batt = HelioBatteryReading.parseChannel(msg.payload) {
            onBattery?(batt.level, batt.charging)
        }
        // Unsolicited realtime steps push on 0x0016 (filtered by plausibility guard against post-OTA counter glitches!)
        if msg.endpoint == HelioEndpoint.realtimeActivity, let st = HelioStepTotals.parseMessage(msg.payload) {
            if st.isPlausible {
                onRealtimeSteps?(st)
            }
        }
        // Unsolicited sleep state (06 01/00) and health alerts (0D ...) on 0x001D
        if msg.endpoint == HelioEndpoint.openApp {
            if let asleep = HelioSleepStatePushCodec.parse(msg.payload) {
                onSleepStateChanged?(asleep)
                onLog?(asleep ? "🌙 Helio detectó inicio de sueño en vivo." : "☀️ Helio detectó despertar en vivo.")
                return
            }
            if let alert = HelioHealthAlert.parse(msg.payload) {
                onHealthAlert?(alert)
                onLog?("⚠️ Alerta de salud Helio: \(alert.type.spanishLabel) (\(alert.value)).")
                return
            }
        }
        // Unsolicited DeviceFeatures push on 0x0028
        if msg.endpoint == HelioEndpoint.deviceFeatures, msg.payload.first == HelioDeviceFeatures.pushOp,
           let feat = HelioDeviceFeatures.parseMessage(msg.payload) {
            deviceFeatures = feat
            onDeviceFeatures?(feat)
            return
        }
        // Unsolicited Settings changed push (04) on 0x000A
        if msg.endpoint == HelioEndpoint.settings, msg.payload.first == HelioSettingsCodec.opReply,
           let grp = HelioSettingsCodec.parse(msg.payload, protocolVersion: settingsProtocolVersion) {
            applyParsedSettingsGroup(grp)
        }
        // Unsolicited Alarms changed push (0F) on 0x000F
        if msg.endpoint == HelioEndpoint.alarms, msg.payload.first == HelioAlarmCodec.opChangedPush {
            Task { @MainActor [weak self] in
                await self?.refreshNativeAlarms()
            }
            return
        }
        // Unsolicited SportSession pushes (0x11/0x12/0x13/0x14) on 0x0019
        if msg.endpoint == HelioEndpoint.sportSession, let push = HelioSportSessionCodec.parsePush(msg.payload) {
            if case .data(let hr, _) = push, let hr {
                onLiveHr?(hr)
            }
            onSportSessionPush?(push)
            return
        }
        // Unsolicited GDSP notifyDataAvailable (11 <type>) on 0x004B -> debounced incremental sync!
        if msg.endpoint == HelioEndpoint.history, msg.payload.first == HelioGdspOp.notifyDataAvailable, msg.payload.count >= 2 {
            let typeCode = msg.payload[1]
            onDataAvailablePush?(typeCode)
            scheduleDebouncedPushSync(typeCode: typeCode)
            return
        }
        queue(for: msg.endpoint).push(msg.payload)
    }

    private func scheduleDebouncedPushSync(typeCode: UInt8) {
        guard isAuthenticated, isPostAuthReady, !stopped, !isSyncingHistory, hasGdspDataCharacteristic else { return }
        dataAvailableDebounceTask?.cancel()
        dataAvailableDebounceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 12_000_000_000)
            guard let self, !Task.isCancelled, !self.stopped, self.isAuthenticated, !self.isSyncingHistory else { return }
            let cursors = self.savedCursorsProvider?() ?? [:]
            self.onLog?("🔔 Helio anunció nuevos datos (tipo \(typeCode)); sincronizando incremento…")
            self.triggerHistorySync(savedCursors: cursors, fullResync: false)
        }
    }

    // MARK: - Lifecycle

    func start(
        authKey: Data,
        savedCursors: [UInt8: Int64],
        startChannelLiveHr: Bool,
        hasGdspDataChar: Bool = true
    ) {
        stop()
        stopped = false
        payloadMtu = 20
        nextSessionId = 0
        channelVersion = nil
        serviceList = HelioServiceList(endpoints: [:])
        cipher = nil
        isAuthenticated = false
        isPostAuthReady = false
        awaitEncryptedAcks = true
        consecutiveAckTimeouts = 0
        supportsMotorVibrate = false
        channelLiveHrActive = false
        deviceFeatures = nil
        settingsProtocolVersion = nil
        healthSettingsGroup = nil
        generalSettingsGroup = nil
        deviceInfoSettingsGroup = nil
        healthSettingsSnapshot = HelioHealthSettingsSnapshot()
        alarmCapabilities = nil
        nativeAlarms = []
        sportCapabilities = nil
        findDeviceInitializedThisLink = false
        hasGdspDataCharacteristic = hasGdspDataChar
        reassembler?.reset()

        let keyBytes = [UInt8](authKey)
        handshakeTask = Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                try await self.performHandshake(authKey: keyBytes)
                guard !self.stopped else { return }
                let shouldStartHr = startChannelLiveHr && !(self.isStandardHrNotifying?() ?? false)
                await self.performPostAuthSetup(startChannelLiveHr: shouldStartHr)
                guard !self.stopped else { return }
                self.isPostAuthReady = true
                // Notify listeners ONLY after MTU/Time/Battery/Steps post-auth setup finishes (zero TX collision!)
                self.onAuthenticated?()
                if self.hasGdspDataCharacteristic {
                    self.triggerHistorySync(savedCursors: savedCursors, fullResync: false)
                }
            } catch let authErr as HelioAuthError {
                self.isAuthenticated = false
                self.isPostAuthReady = false
                let isPermanent = (authErr.status == 0x26 || authErr.status == 0x07 || authErr.status == 0x81)
                self.onLog?("🔐 Autenticación Helio fallida: \(authErr.message)")
                self.onAuthRejected?(authErr.message, isPermanent)
            } catch {
                self.isAuthenticated = false
                self.isPostAuthReady = false
                if !self.stopped {
                    self.onLog?("⚠ Handshake canal cifrado Helio fallido: \(error.localizedDescription)")
                }
            }
        }
    }

    func stop() {
        stopped = true
        handshakeTask?.cancel()
        handshakeTask = nil
        historySyncTask?.cancel()
        historySyncTask = nil
        liveHrKeepAliveTask?.cancel()
        liveHrKeepAliveTask = nil
        findDeviceStopTask?.cancel()
        findDeviceStopTask = nil
        sportPauseKeepAliveTask?.cancel()
        sportPauseKeepAliveTask = nil
        dataAvailableDebounceTask?.cancel()
        dataAvailableDebounceTask = nil
        isAuthenticated = false
        isPostAuthReady = false
        channelLiveHrActive = false
        findDeviceInitializedThisLink = false
        if isSyncingHistory {
            isSyncingHistory = false
            onSyncStateChanged?(false, nil)
        }
        cipher = nil
        supportsMotorVibrate = false
        control0016Queue.drain()
        control0016Queue.cancelWaiter()
        gdspData0005Queue.drain()
        gdspData0005Queue.cancelWaiter()
        for q in endpointQueues.values {
            q.drain()
            q.cancelWaiter()
        }
        reassembler?.reset()
    }

    /// Queries battery & charging state on authenticated `0x0029` (serialized via txLock).
    func pollBatteryOnce() {
        guard isAuthenticated, isPostAuthReady, !stopped, !isSyncingHistory, serviceList.has(HelioEndpoint.battery) else { return }
        Task { @MainActor [weak self] in
            guard let self, !self.stopped, self.isAuthenticated else { return }
            if let bReply = try? await self.request(
                endpoint: HelioEndpoint.battery,
                payload: HelioBatteryReading.getRequest,
                timeoutSeconds: 3.0,
                matches: { $0.first == 0x04 || $0.first == 0x05 }
            ), let batt = HelioBatteryReading.parseChannel(bReply) {
                self.onBattery?(batt.level, batt.charging)
            }
        }
    }

    /// Stops authenticated `0x0048` live HR if standard BLE `0x180D` (`0x2A37`) becomes active so both never double-stream.
    func stopAuthenticatedLiveHrIfNeeded() {
        guard channelLiveHrActive else { return }
        channelLiveHrActive = false
        liveHrKeepAliveTask?.cancel()
        liveHrKeepAliveTask = nil
        guard isAuthenticated, !stopped else { return }
        Task { @MainActor [weak self] in
            guard let self, self.isAuthenticated, !self.stopped else { return }
            if self.serviceList.has(HelioEndpoint.heartRate) {
                try? await self.send(endpoint: HelioEndpoint.heartRate, payload: HelioChannelLiveHrCodec.unsubscribeHr, wantReply: false)
            }
            if self.serviceList.has(HelioEndpoint.openApp) {
                try? await self.send(endpoint: HelioEndpoint.openApp, payload: HelioChannelLiveHrCodec.openAppClose, wantReply: false)
            }
        }
    }

    // MARK: - Handshake & Post-Auth Services

    private func performHandshake(authKey: [UInt8]) async throws {
        onLog?("🔐 Iniciando canal cifrado Zepp OS v2 (0xFEE0)…")

        // 1. Channel version query on 0016
        control0016Queue.drain()
        writeControl0016?(HelioChannelVersion.request)
        var parsedVer: HelioChannelVersion? = nil
        let deadlineVer = Date().addingTimeInterval(5.5)
        while Date() < deadlineVer && !stopped {
            let rem = max(deadlineVer.timeIntervalSinceNow, 0.1)
            guard let pkt = await control0016Queue.next(timeoutSeconds: rem) else { break }
            if let v = HelioChannelVersion.parse(pkt) {
                parsedVer = v
                break
            }
        }
        guard let ver = parsedVer else {
            throw SessionError.timeout("sin respuesta a consulta de versión 0x0016")
        }
        guard ver.version == 2, ver.encryptEnable != nil else {
            throw SessionError.protocolError("Canal no compatible (v\(ver.version))")
        }
        self.channelVersion = ver

        // 2. Services list on endpoint 0x0000 (without ACK_REQ)
        let svcReply = try await request(
            endpoint: HelioEndpoint.services,
            payload: HelioServiceList.request,
            timeoutSeconds: 6.0,
            wantReply: false
        ) { $0.first == 0x04 }
        guard let list = HelioServiceList.parse(svcReply) else {
            throw SessionError.protocolError("Lista de servicios 0x0000 inválida")
        }
        self.serviceList = list
        self.supportsMotorVibrate = list.has(HelioEndpoint.motorVibrate) || list.has(HelioEndpoint.findDevice)
        let epHexList = list.endpoints.keys.sorted().map { String(format: "0x%04X", $0) }.joined(separator: ",")
        onLog?("📡 Servicios 0x0000 Helio (\(list.endpoints.count)): \(epHexList)")
        guard list.has(HelioEndpoint.auth) else {
            throw SessionError.protocolError("La pulsera no expone el endpoint de autenticación 0x0082")
        }

        // 3. Optional authorization info probe (matches Zepp connect sequence)
        _ = try? await authRequest(command: HelioAuthConst.cmdInfo, payload: [HelioAuthConst.cmdInfo], timeoutSeconds: 4.0)

        // 4. Two-step NIST B-163 ECDH + AES-128 handshake on 0x0082
        let hs = try HelioAuthHandshake(authKey: authKey)
        let step1Reply = try await authRequest(command: HelioAuthConst.cmdKeyExchange, payload: hs.step1Request, timeoutSeconds: 15.0)
        let step2Req = try hs.handleStep1Reply(step1Reply)
        let step2Reply = try await authRequest(command: HelioAuthConst.cmdProve, payload: step2Req, timeoutSeconds: 15.0)
        self.cipher = try hs.handleStep2Reply(step2Reply)
        self.isAuthenticated = true
        onLog?("✓ Helio Strap autenticada (B-163 + AES-128 · \(list.endpoints.count) servicios).")
    }

    private func authRequest(command: UInt8, payload: [UInt8], timeoutSeconds: Double) async throws -> [UInt8] {
        let reply = try await request(
            endpoint: HelioEndpoint.auth,
            payload: payload,
            timeoutSeconds: timeoutSeconds,
            wantReply: true
        ) { HelioAuthConst.stripReply(command: command, reply: $0) != nil }
        guard let stripped = HelioAuthConst.stripReply(command: command, reply: reply) else {
            throw SessionError.protocolError("Respuesta de autenticación inesperada")
        }
        return stripped
    }

    private func performPostAuthSetup(startChannelLiveHr: Bool) async {
        // 1. Negotiate larger payload MTU via ConnectModule (0x0015)
        if serviceList.has(HelioEndpoint.connect),
           let mtuReply = try? await request(endpoint: HelioEndpoint.connect, payload: HelioConnectCodec.mtuQuery, timeoutSeconds: 3.0, matches: { $0.first == 0x02 }),
           let reportedMtu = HelioConnectCodec.parseMtuReply(mtuReply) {
            let iosMax = maxBleWriteLength?() ?? 182
            let effective = min(reportedMtu, max(iosMax, 20))
            if effective > payloadMtu {
                payloadMtu = effective
                onLog?("⚡ MTU canal Helio actualizado a \(payloadMtu) B.")
            }
        }

        // 1b. Query DeviceFeatures (0x0028) for exact activityRecordSize & SpO2/GDSP capability bits
        if serviceList.has(HelioEndpoint.deviceFeatures),
           let fReply = try? await request(
                endpoint: HelioEndpoint.deviceFeatures,
                payload: HelioDeviceFeatures.queryRequest,
                timeoutSeconds: 3.0,
                matches: { $0.first == HelioDeviceFeatures.replyOp }
           ), let feat = HelioDeviceFeatures.parseMessage(fReply) {
            deviceFeatures = feat
            onDeviceFeatures?(feat)
            let actSz = feat.activityRecordSize.map { "\($0)B" } ?? "auto"
            onLog?("🧩 DeviceFeatures 0x0028: actividad \(actSz), SpO₂ v\(feat.isSpo2Versioned == true ? "2" : "1").")
        }

        // 2. Sync phone wall-clock time & DST hint to strap (0x0047)
        if serviceList.has(HelioEndpoint.time) {
            var timeVer = 1
            if let tvReply = try? await request(
                endpoint: HelioEndpoint.time,
                payload: HelioTimeSyncCodec.versionRequest,
                timeoutSeconds: 2.5,
                matches: { $0.first == 0x02 }
            ), let parsedVer = HelioTimeSyncCodec.parseVersion(tvReply) {
                timeVer = parsedVer
            }
            _ = try? await request(
                endpoint: HelioEndpoint.time,
                payload: HelioTimeSyncCodec.setRequest(),
                timeoutSeconds: 3.0,
                matches: { $0.first == 0x06 }
            )
            if timeVer >= 2 {
                _ = try? await request(
                    endpoint: HelioEndpoint.time,
                    payload: HelioTimeSyncCodec.nextDstRequest(),
                    timeoutSeconds: 2.5,
                    matches: { $0.first == 0x08 }
                )
            }
        }

        // 2b. Push UserInfo profile & wear location to strap (0x0017) for accurate on-strap HR/kcal/sleep math
        if serviceList.has(HelioEndpoint.userInfo), let profileBytes = userProfilePayloadProvider?() {
            _ = try? await request(
                endpoint: HelioEndpoint.userInfo,
                payload: profileBytes,
                timeoutSeconds: 3.0,
                matches: { $0.first == 0x02 }
            )
        }

        // 3. Query Battery (0x0029)
        if serviceList.has(HelioEndpoint.battery) {
            _ = try? await request(
                endpoint: HelioEndpoint.battery,
                payload: HelioBatteryReading.versionRequest,
                timeoutSeconds: 2.5,
                matches: { $0.first == 0x02 }
            )
            if let bReply = try? await request(
                endpoint: HelioEndpoint.battery,
                payload: HelioBatteryReading.getRequest,
                timeoutSeconds: 3.0,
                matches: { $0.first == 0x04 || $0.first == 0x05 }
            ), let batt = HelioBatteryReading.parseChannel(bReply) {
                onBattery?(batt.level, batt.charging)
            }
        }

        // 4. Query Realtime Steps / Distance / Kcal (0x0016)
        if serviceList.has(HelioEndpoint.realtimeActivity) {
            if let sReply = try? await request(
                endpoint: HelioEndpoint.realtimeActivity,
                payload: HelioStepTotals.queryRequest,
                timeoutSeconds: 3.0,
                matches: { $0.first == 0x04 }
            ), let totals = HelioStepTotals.parseMessage(sReply), totals.isPlausible {
                onRealtimeSteps?(totals)
            }
            try? await send(endpoint: HelioEndpoint.realtimeActivity, payload: HelioStepTotals.notifyOnRequest, wantReply: false)
        }

        // 4b. Read native firmware Settings (0x000A: Health 24h HR/Stress/SpO2/HR Push, Wear Status, Fast Recharge, Restart)
        if serviceList.has(HelioEndpoint.settings) {
            await fetchNativeSettingsOnConnect()
        }

        // 4c. Query native firmware Alarm capabilities & current alarm list (0x000F)
        if serviceList.has(HelioEndpoint.alarms) {
            await refreshNativeAlarms()
        }

        // 5. Start authenticated Live HR stream (0x001D + 0x0048) ONLY if standard 0x180D is not already streaming
        if startChannelLiveHr && !(isStandardHrNotifying?() ?? false) && serviceList.has(HelioEndpoint.heartRate) {
            await startAuthenticatedLiveHr()
        }
    }

    func startAuthenticatedLiveHr() async {
        guard isAuthenticated, !stopped, serviceList.has(HelioEndpoint.heartRate) else { return }
        channelLiveHrActive = true
        if serviceList.has(HelioEndpoint.openApp) {
            try? await send(endpoint: HelioEndpoint.openApp, payload: HelioChannelLiveHrCodec.openAppStart, wantReply: false)
        }
        try? await send(endpoint: HelioEndpoint.heartRate, payload: HelioChannelLiveHrCodec.subscribeHr, wantReply: false)

        liveHrKeepAliveTask?.cancel()
        liveHrKeepAliveTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 10_000_000_000)
                guard let self, !self.stopped, self.isAuthenticated, self.channelLiveHrActive else { break }
                if !self.isSyncingHistory, self.serviceList.has(HelioEndpoint.openApp) {
                    try? await self.send(endpoint: HelioEndpoint.openApp, payload: HelioChannelLiveHrCodec.openAppKeepAlive, wantReply: false)
                }
            }
        }
    }

    // MARK: - Physical Wrist Motor Vibration (0x0018 / 0x001A)

    @discardableResult
    func vibrateWrist(high: Bool) -> Bool {
        guard isAuthenticated, !stopped else { return false }
        if serviceList.has(HelioEndpoint.motorVibrate) {
            let pattern: [UInt16] = high ? [400, 180, 400, 180, 500, 0] : [220, 140, 220, 0]
            let payload = HelioMotorVibrateCodec.play(patternMs: pattern)
            Task { @MainActor [weak self] in
                try? await self?.send(endpoint: HelioEndpoint.motorVibrate, payload: payload, wantReply: false)
            }
            return true
        }
        if serviceList.has(HelioEndpoint.findDevice) {
            // FindDevice 0x001A requires >= 1.5s hold to vibrate reliably and one-time `[0x01]` init on fresh link.
            let buzzNs: UInt64 = high ? 2_200_000_000 : 1_500_000_000
            let needsInit = !findDeviceInitializedThisLink
            findDeviceInitializedThisLink = true
            findDeviceStopTask?.cancel()
            findDeviceStopTask = Task { @MainActor [weak self] in
                guard let self else { return }
                if needsInit {
                    try? await self.send(endpoint: HelioEndpoint.findDevice, payload: HelioFindDeviceCodec.versionInit, wantReply: false)
                }
                try? await self.send(endpoint: HelioEndpoint.findDevice, payload: HelioFindDeviceCodec.buzz, wantReply: false)
                try? await Task.sleep(nanoseconds: buzzNs)
                guard !Task.isCancelled, !self.stopped, self.isAuthenticated else { return }
                try? await self.send(endpoint: HelioEndpoint.findDevice, payload: HelioFindDeviceCodec.stop, wantReply: false)
            }
            return true
        }
        return false
    }

    // MARK: - Native Settings (0x000A), Alarms (0x000F), UserInfo (0x0017) & SportSession (0x0019)

    private func applyParsedSettingsGroup(_ grp: HelioSettingsGroup) {
        switch grp.group {
        case HelioSettingsCodec.groupHealth:
            healthSettingsGroup = healthSettingsGroup?.updated(with: grp) ?? grp
        case HelioSettingsCodec.groupGeneral:
            generalSettingsGroup = generalSettingsGroup?.updated(with: grp) ?? grp
        case HelioSettingsCodec.groupDeviceInfo:
            deviceInfoSettingsGroup = deviceInfoSettingsGroup?.updated(with: grp) ?? grp
        default:
            return
        }
        var snap = healthSettingsSnapshot
        if let h = healthSettingsGroup {
            if let iv = h[HelioSettingsCodec.keyHrInterval]?.number {
                snap.hrContinuous = (iv == Int64(HelioSettingsCodec.hrContinuousValue))
            }
            if let b = h[HelioSettingsCodec.keyActivityHr]?.boolValue { snap.activityHrEnabled = b }
            if let b = h[HelioSettingsCodec.keyStress]?.boolValue { snap.stressEnabled = b }
            if let b = h[HelioSettingsCodec.keySmartSpo2]?.boolValue { snap.smartSpo2Enabled = b }
            if let b = h[HelioSettingsCodec.keyHrPush]?.boolValue { snap.hrPushEnabled = b }
        }
        if let d = deviceInfoSettingsGroup, let w = d[HelioSettingsCodec.keyWearStatus]?.boolValue {
            snap.wearStatus = w
        }
        if let g = generalSettingsGroup {
            if let fr = g[HelioSettingsCodec.keyFastRecharge]?.boolValue { snap.fastRechargeEnabled = fr }
            snap.supportsRestart = (g[HelioSettingsCodec.keyRestart] != nil)
        }
        healthSettingsSnapshot = snap
        onHealthSettingsChanged?(snap)
    }

    private func fetchNativeSettingsOnConnect() async {
        guard isAuthenticated, !stopped, serviceList.has(HelioEndpoint.settings) else { return }
        if let vReply = try? await request(
            endpoint: HelioEndpoint.settings,
            payload: HelioSettingsCodec.versionRequest,
            timeoutSeconds: 3.0,
            matches: { $0.first == HelioSettingsCodec.opVersion + 1 }
        ), let proto = HelioSettingsCodec.parseVersion(vReply) {
            settingsProtocolVersion = proto.version
        }
        let ver = settingsProtocolVersion
        if let hReply = try? await request(
            endpoint: HelioEndpoint.settings,
            payload: HelioSettingsCodec.query(group: HelioSettingsCodec.groupHealth),
            timeoutSeconds: 3.5,
            matches: { HelioSettingsCodec.isReply(to: HelioSettingsCodec.groupHealth, reply: $0) }
        ), let hGrp = HelioSettingsCodec.parse(hReply, protocolVersion: ver) {
            applyParsedSettingsGroup(hGrp)
            // Auto-repair Zepp invariant: if continuous HR is enabled while activity HR switch is off, turn activity HR on!
            if hGrp[HelioSettingsCodec.keyHrInterval]?.number == Int64(HelioSettingsCodec.hrContinuousValue),
               hGrp[HelioSettingsCodec.keyActivityHr]?.boolValue == false {
                let repair = HelioSettingsCodec.write(
                    group: HelioSettingsCodec.groupHealth,
                    version: hGrp.version,
                    settings: [
                        HelioSettingsCodec.enumSetting(key: HelioSettingsCodec.keyHrInterval, value: HelioSettingsCodec.hrContinuousValue),
                        HelioSettingsCodec.boolSetting(key: HelioSettingsCodec.keyActivityHr, on: true)
                    ]
                )
                _ = try? await request(
                    endpoint: HelioEndpoint.settings,
                    payload: repair,
                    timeoutSeconds: 3.0,
                    matches: { $0.first == HelioSettingsCodec.opWrite + 1 }
                )
            }
        }
        if let gReply = try? await request(
            endpoint: HelioEndpoint.settings,
            payload: HelioSettingsCodec.query(group: HelioSettingsCodec.groupGeneral),
            timeoutSeconds: 3.5,
            matches: { HelioSettingsCodec.isReply(to: HelioSettingsCodec.groupGeneral, reply: $0) }
        ), let gGrp = HelioSettingsCodec.parse(gReply, protocolVersion: ver) {
            applyParsedSettingsGroup(gGrp)
        }
        if let dReply = try? await request(
            endpoint: HelioEndpoint.settings,
            payload: HelioSettingsCodec.query(group: HelioSettingsCodec.groupDeviceInfo, keys: [HelioSettingsCodec.keyWearStatus], withOptions: false),
            timeoutSeconds: 3.0,
            matches: { HelioSettingsCodec.isReply(to: HelioSettingsCodec.groupDeviceInfo, reply: $0) }
        ), let dGrp = HelioSettingsCodec.parse(dReply, protocolVersion: ver) {
            applyParsedSettingsGroup(dGrp)
        }
    }

    func setHealthBoolSetting(key: UInt8, enabled: Bool) {
        guard isAuthenticated, !stopped, serviceList.has(HelioEndpoint.settings) else { return }
        Task { @MainActor [weak self] in
            guard let self, self.isAuthenticated, !self.stopped else { return }
            if self.healthSettingsGroup == nil {
                await self.fetchNativeSettingsOnConnect()
            }
            guard let grp = self.healthSettingsGroup else { return }
            let cmd = HelioSettingsCodec.write(
                group: HelioSettingsCodec.groupHealth,
                version: grp.version,
                settings: [HelioSettingsCodec.boolSetting(key: key, on: enabled)]
            )
            if let rep = try? await self.request(
                endpoint: HelioEndpoint.settings,
                payload: cmd,
                timeoutSeconds: 3.5,
                matches: { $0.first == HelioSettingsCodec.opWrite + 1 }
            ), HelioSettingsCodec.isWriteSuccess(rep) {
                let updated = HelioSettingsGroup(
                    group: grp.group,
                    version: grp.version,
                    settings: [key: HelioSettingsCodec.boolSetting(key: key, on: enabled)]
                )
                self.applyParsedSettingsGroup(updated)
                self.onLog?("✓ Ajuste Helio 0x000A (0x\(String(format: "%02X", key))) → \(enabled ? "ON" : "OFF").")
            }
        }
    }

    func setContinuousHrEnabled(_ enabled: Bool) {
        guard isAuthenticated, !stopped, serviceList.has(HelioEndpoint.settings) else { return }
        Task { @MainActor [weak self] in
            guard let self, self.isAuthenticated, !self.stopped else { return }
            if self.healthSettingsGroup == nil {
                await self.fetchNativeSettingsOnConnect()
            }
            guard let grp = self.healthSettingsGroup else { return }
            let intervalVal: UInt8 = enabled ? HelioSettingsCodec.hrContinuousValue : 5
            var toWrite: [HelioSetting] = [
                HelioSettingsCodec.enumSetting(key: HelioSettingsCodec.keyHrInterval, value: intervalVal)
            ]
            if grp[HelioSettingsCodec.keyActivityHr] != nil {
                toWrite.append(HelioSettingsCodec.boolSetting(key: HelioSettingsCodec.keyActivityHr, on: enabled))
            }
            let cmd = HelioSettingsCodec.write(group: HelioSettingsCodec.groupHealth, version: grp.version, settings: toWrite)
            if let rep = try? await self.request(
                endpoint: HelioEndpoint.settings,
                payload: cmd,
                timeoutSeconds: 3.5,
                matches: { $0.first == HelioSettingsCodec.opWrite + 1 }
            ), HelioSettingsCodec.isWriteSuccess(rep) {
                var map: [UInt8: HelioSetting] = [:]
                for s in toWrite { map[s.key] = s }
                self.applyParsedSettingsGroup(HelioSettingsGroup(group: grp.group, version: grp.version, settings: map))
                self.onLog?("✓ Medición FC 24h Helio → \(enabled ? "Continua" : "Cada 5 min").")
            }
        }
    }

    func rebootStrap() {
        guard isAuthenticated, !stopped, serviceList.has(HelioEndpoint.settings) else { return }
        Task { @MainActor [weak self] in
            guard let self, self.isAuthenticated, !self.stopped else { return }
            if self.generalSettingsGroup == nil {
                await self.fetchNativeSettingsOnConnect()
            }
            guard let grp = self.generalSettingsGroup, grp[HelioSettingsCodec.keyRestart] != nil else {
                self.onLog?("⚠ Esta versión de firmware Helio no expone reinicio remoto (clave 0x2D).")
                return
            }
            let cmd = HelioSettingsCodec.write(
                group: HelioSettingsCodec.groupGeneral,
                version: grp.version,
                settings: [HelioSettingsCodec.boolSetting(key: HelioSettingsCodec.keyRestart, on: true)]
            )
            _ = try? await self.request(
                endpoint: HelioEndpoint.settings,
                payload: cmd,
                timeoutSeconds: 3.0,
                matches: { $0.first == HelioSettingsCodec.opWrite + 1 }
            )
            self.onLog?("🔄 Comando de reinicio enviado a Amazfit Helio Strap (0x000A).")
        }
    }

    func sendUserProfileNow(_ payload: [UInt8]) {
        guard isAuthenticated, isPostAuthReady, !stopped, serviceList.has(HelioEndpoint.userInfo) else { return }
        Task { @MainActor [weak self] in
            guard let self, self.isAuthenticated, !self.stopped else { return }
            _ = try? await self.request(
                endpoint: HelioEndpoint.userInfo,
                payload: payload,
                timeoutSeconds: 3.0,
                matches: { $0.first == 0x02 }
            )
        }
    }

    func refreshNativeAlarms() async {
        guard isAuthenticated, !stopped, serviceList.has(HelioEndpoint.alarms) else { return }
        if alarmCapabilities == nil,
           let vRep = try? await request(
                endpoint: HelioEndpoint.alarms,
                payload: HelioAlarmCodec.versionRequest,
                timeoutSeconds: 3.0,
                matches: { $0.first == HelioAlarmCodec.opVersion + 1 }
           ) {
            alarmCapabilities = HelioAlarmCodec.parseVersion(vRep)
        }
        let titles = alarmCapabilities?.titles ?? false
        if let lRep = try? await request(
            endpoint: HelioEndpoint.alarms,
            payload: HelioAlarmCodec.listRequest,
            timeoutSeconds: 3.5,
            matches: { $0.first == HelioAlarmCodec.opList + 1 }
        ), let list = HelioAlarmCodec.parseList(lRep, titles: titles) {
            nativeAlarms = list
            onNativeAlarmsChanged?(list)
        }
    }

    /// Programs or disables slot 0 inside the Helio Strap's own firmware alarm table (`0x000F`),
    /// so the wrist motor vibrates at wake time EVEN IF Bluetooth drops or the iPhone powers off!
    func syncNativeWakeAlarm(enabled: Bool, hour: Int, minute: Int, appleWeekdays: [Int], smartWake: Bool) {
        guard isAuthenticated, isPostAuthReady, !stopped, serviceList.has(HelioEndpoint.alarms) else { return }
        Task { @MainActor [weak self] in
            guard let self, self.isAuthenticated, !self.stopped else { return }
            if self.alarmCapabilities == nil {
                await self.refreshNativeAlarms()
            }
            let caps = self.alarmCapabilities
            let titles = caps?.titles ?? false
            let workdays = caps?.workdaysSupported ?? false
            let smart = smartWake && (caps?.smartSupported ?? true)
            let daysMask = HelioAlarm.daysMask(fromAppleWeekdays: appleWeekdays)
            let existingSlot0 = self.nativeAlarms.first { $0.index == 0 }

            if !enabled {
                guard existingSlot0 != nil else { return }
                let delReq = HelioAlarmCodec.delete(index: 0)
                if let rep = try? await self.request(
                    endpoint: HelioEndpoint.alarms,
                    payload: delReq,
                    timeoutSeconds: 3.5,
                    matches: { $0.first == HelioAlarmCodec.opDelete + 1 }
                ), HelioAlarmCodec.isSuccess(request: delReq, reply: rep) {
                    self.nativeAlarms.removeAll { $0.index == 0 }
                    self.onNativeAlarmsChanged?(self.nativeAlarms)
                    self.onLog?("⏰ Alarma nativa en firmware Helio desactivada (0x000F).")
                }
                return
            }

            let target = HelioAlarm(
                index: 0,
                hour: min(max(hour, 0), 23),
                minute: min(max(minute, 0), 59),
                days: daysMask,
                enabled: true,
                smart: smart,
                flags: existingSlot0?.flags ?? 0,
                source: 1,
                title: titles ? "Improving" : nil
            )
            let req = (existingSlot0 != nil)
                ? HelioAlarmCodec.modify(target, titles: titles, workdays: workdays)
                : HelioAlarmCodec.add(target, titles: titles, workdays: workdays)
            let expectedReplyOp = req[0] &+ 1
            if let rep = try? await self.request(
                endpoint: HelioEndpoint.alarms,
                payload: req,
                timeoutSeconds: 3.5,
                matches: { $0.first == expectedReplyOp }
            ), HelioAlarmCodec.isSuccess(request: req, reply: rep) {
                await self.refreshNativeAlarms()
                self.onLog?(String(format: "⏰ Alarma nativa guardada en firmware Helio (%02d:%02d%@).", target.hour, target.minute, smart ? " · Smart Wake" : ""))
            }
        }
    }

    // MARK: - Native SportSession Control (Endpoint 0x0019)

    func startSportSession(sportType: Int, startEpoch: Int64) {
        guard isAuthenticated, !stopped, serviceList.has(HelioEndpoint.sportSession) else { return }
        sportPauseKeepAliveTask?.cancel()
        sportPauseKeepAliveTask = nil
        Task { @MainActor [weak self] in
            guard let self, self.isAuthenticated, !self.stopped else { return }
            if self.sportCapabilities == nil {
                let vReq = HelioSportSessionCodec.versionRequest
                if let vRep = try? await self.request(
                    endpoint: HelioEndpoint.sportSession,
                    payload: vReq,
                    timeoutSeconds: 3.0,
                    matches: { HelioSportSessionCodec.isReply(to: vReq, reply: $0) }
                ) {
                    self.sportCapabilities = HelioSportSessionCodec.parseVersion(vRep)
                }
            }
            if let caps = self.sportCapabilities {
                let cfgReq = HelioSportSessionCodec.config(sportType: sportType, caps: caps, recoveryHr: true)
                _ = try? await self.request(
                    endpoint: HelioEndpoint.sportSession,
                    payload: cfgReq,
                    timeoutSeconds: 3.0,
                    matches: { HelioSportSessionCodec.isReply(to: cfgReq, reply: $0) }
                )
            }
            let stReq = HelioSportSessionCodec.state(.start, startTime: startEpoch, elapsedSeconds: 0, caps: self.sportCapabilities)
            if let rep = try? await self.request(
                endpoint: HelioEndpoint.sportSession,
                payload: stReq,
                timeoutSeconds: 3.0,
                matches: { HelioSportSessionCodec.isReply(to: stReq, reply: $0) }
            ), HelioSportSessionCodec.isOk(rep) {
                self.onLog?("🏃 Sesión deportiva 0x0019 iniciada en Helio Strap (tipo \(sportType)).")
            }
        }
    }

    func pauseSportSession(elapsedSeconds: Int64) {
        guard isAuthenticated, !stopped, serviceList.has(HelioEndpoint.sportSession) else { return }
        let stReq = HelioSportSessionCodec.state(.pause, startTime: 0, elapsedSeconds: elapsedSeconds, caps: sportCapabilities)
        Task { @MainActor [weak self] in
            guard let self, self.isAuthenticated, !self.stopped else { return }
            _ = try? await self.request(
                endpoint: HelioEndpoint.sportSession,
                payload: stReq,
                timeoutSeconds: 2.5,
                matches: { HelioSportSessionCodec.isReply(to: stReq, reply: $0) }
            )
        }
        sportPauseKeepAliveTask?.cancel()
        sportPauseKeepAliveTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                guard let self, !Task.isCancelled, !self.stopped, self.isAuthenticated else { break }
                try? await self.send(endpoint: HelioEndpoint.sportSession, payload: HelioSportSessionCodec.pauseKeepAlive, wantReply: false)
            }
        }
    }

    func resumeSportSession(elapsedSeconds: Int64) {
        sportPauseKeepAliveTask?.cancel()
        sportPauseKeepAliveTask = nil
        guard isAuthenticated, !stopped, serviceList.has(HelioEndpoint.sportSession) else { return }
        let stReq = HelioSportSessionCodec.state(.resume, startTime: 0, elapsedSeconds: elapsedSeconds, caps: sportCapabilities)
        Task { @MainActor [weak self] in
            guard let self, self.isAuthenticated, !self.stopped else { return }
            _ = try? await self.request(
                endpoint: HelioEndpoint.sportSession,
                payload: stReq,
                timeoutSeconds: 2.5,
                matches: { HelioSportSessionCodec.isReply(to: stReq, reply: $0) }
            )
        }
    }

    func stopSportSession(elapsedSeconds: Int64, abandon: Bool = false) {
        sportPauseKeepAliveTask?.cancel()
        sportPauseKeepAliveTask = nil
        guard isAuthenticated, !stopped, serviceList.has(HelioEndpoint.sportSession) else { return }
        let stReq = HelioSportSessionCodec.state(abandon ? .abandon : .stop, startTime: 0, elapsedSeconds: elapsedSeconds, caps: sportCapabilities)
        Task { @MainActor [weak self] in
            guard let self, self.isAuthenticated, !self.stopped else { return }
            _ = try? await self.request(
                endpoint: HelioEndpoint.sportSession,
                payload: stReq,
                timeoutSeconds: 3.0,
                matches: { HelioSportSessionCodec.isReply(to: stReq, reply: $0) }
            )
            self.onLog?(abandon ? "🏃 Sesión 0x0019 descartada en Helio." : "🏃 Sesión 0x0019 finalizada en Helio.")
        }
    }

    // MARK: - GDSP Historical Sync (Endpoint 0x004B + HUAMI 0005)

    func triggerHistorySync(savedCursors: [UInt8: Int64], fullResync: Bool) {
        guard isAuthenticated, isPostAuthReady, !stopped, !isSyncingHistory else { return }
        guard hasGdspDataCharacteristic else {
            onLog?("⚠ Característica de datos GDSP (0005) no disponible en esta conexión.")
            return
        }
        guard serviceList.has(HelioEndpoint.history) else {
            onLog?("⚠ La pulsera no anunció el endpoint de histórico GDSP (0x004B).")
            return
        }
        // Mark syncing SYNCHRONOUSLY before spawning Task so rapid double triggers are strictly coalesced!
        isSyncingHistory = true
        onSyncStateChanged?(true, "Consultando tipos de datos…")
        historySyncTask?.cancel()
        historySyncTask = Task { @MainActor [weak self] in
            await self?.runGdspHistorySync(savedCursors: savedCursors, fullResync: fullResync)
        }
    }

    private func runGdspHistorySync(savedCursors: [UInt8: Int64], fullResync: Bool) async {
        defer {
            isSyncingHistory = false
            onSyncStateChanged?(false, nil)
            // Refresh authenticated live HR subscription if it was active prior to a long GDSP sync
            if channelLiveHrActive && !stopped && isAuthenticated && !(isStandardHrNotifying?() ?? false) {
                Task { @MainActor [weak self] in
                    await self?.startAuthenticatedLiveHr()
                }
            }
        }

        // 1. Query GDSP version & advertised supported types
        var advertisedTypes: Set<UInt8>? = nil
        if let vMsg = await sendGdspCommand(HelioGdspCodec.queryVersion(), expectedOp: HelioGdspOp.queryVersion, timeoutSeconds: 15.0) {
            if case .versionReply(let st, _, let supported) = vMsg, st == HelioGdspOp.statusSuccess {
                advertisedTypes = supported
            }
        }

        let nowSec = Int64(Date().timeIntervalSince1970)
        let defaultLookbackSec: Int64 = fullResync ? (14 * 86_400) : (7 * 86_400)
        // Sleep, RHR & Skin Temperature drive the multi-week personal baseline (matching Zepp ~30d rolling norm).
        // Type 46 streams 30-min chunks (48/day -> 35d <= 1,680 chunks < 2,500 cap), so every sync reaches TODAY!
        let longBaselineLookbackSec: Int64 = fullResync ? (35 * 86_400) : (30 * 86_400)
        let tz = TimeZone.current
        var bundle = HelioDirectSyncBundle()
        bundle.updatedCursorsByType = savedCursors

        let plan: [HelioHistoryType] = HelioHistoryType.syncPlanOrder.filter { hType in
            if let adv = advertisedTypes, !adv.isEmpty, !adv.contains(hType.rawValue) {
                return false
            }
            if let bit = hType.featureGroup2Bit, let supported = deviceFeatures?.group2(bit: bit), !supported {
                return false
            }
            return true
        }

        onLog?("📥 Iniciando descarga directa Helio (\(plan.count) canales históricos)…")

        var pausedForFastRecharge = false

        // Paired Native Workouts (Type 5 SPORT_SUMMARY + Type 6 SPORT_DETAIL 1 Hz HR & 180s recovery tail)
        let shouldFetchWorkouts: Bool = {
            if let adv = advertisedTypes, !adv.isEmpty { return adv.contains(HelioHistoryType.sportSummary.rawValue) }
            return true
        }()
        if shouldFetchWorkouts {
            onSyncStateChanged?(true, "Descargando entrenamientos Helio…")
            var wkCursor: Int64 = {
                if !fullResync,
                   let saved = bundle.updatedCursorsByType[HelioHistoryType.sportSummary.rawValue],
                   saved > nowSec - (45 * 86_400),
                   saved <= nowSec + 300 {
                    return max(saved - 60, nowSec - defaultLookbackSec)
                }
                return nowSec - defaultLookbackSec
            }()
            for _ in 0..<20 {
                guard !stopped, isAuthenticated, !Task.isCancelled else { break }
                let sumRes = await fetchSingleGdspChunk(
                    typeCode: HelioHistoryType.sportSummary.rawValue,
                    sinceEpoch: wkCursor,
                    timeZone: tz,
                    prevCursor: nil,
                    prevHeaderTime: nil
                )
                switch sumRes {
                case .empty:
                    break
                case .fastRecharge:
                    pausedForFastRecharge = true
                    break
                case .failed:
                    break
                case .chunk(let payload, let headerTime, _):
                    let parsedSum = HelioExtendedGdspParsers.parseWorkoutSummary(payload: payload, headerTime: headerTime)
                    // Always query paired SPORT_DETAIL (6) with the SAME cursor per Zepp spec
                    let detRes = await fetchSingleGdspChunk(
                        typeCode: HelioHistoryType.sportDetail.rawValue,
                        sinceEpoch: wkCursor,
                        timeZone: tz,
                        prevCursor: nil,
                        prevHeaderTime: nil
                    )
                    if case .fastRecharge = detRes {
                        pausedForFastRecharge = true
                        break
                    }
                    if let sumRec = parsedSum.record {
                        bundle.workoutSummaries.append(sumRec)
                        if case .chunk(let detPayload, _, _) = detRes,
                           let detRec = HelioExtendedGdspParsers.parseWorkoutDetail(payload: detPayload, trackId: sumRec.timestamp) {
                            bundle.workoutDetails.append(detRec)
                        }
                    }
                    let nextWk = max(parsedSum.nextCursor ?? (headerTime + 1), headerTime + 1)
                    if nextWk > wkCursor && nextWk <= nowSec + 300 {
                        wkCursor = nextWk
                        bundle.updatedCursorsByType[HelioHistoryType.sportSummary.rawValue] = nextWk
                        continue
                    }
                }
                break
            }
        }

        for hType in plan {
            guard !pausedForFastRecharge, !stopped, isAuthenticated, !Task.isCancelled else { break }
            onSyncStateChanged?(true, "Descargando \(hType.label)…")

            let isLongBaselineChannel: Bool = (hType == .skinTemperature || hType == .sleepResult || hType == .hrvRmssd || hType == .hrvSdnn || hType == .restingHr || hType == .restHrRealtime)
            let channelLookbackSec: Int64 = isLongBaselineChannel ? longBaselineLookbackSec : defaultLookbackSec

            var cursor: Int64 = {
                if !fullResync,
                   let saved = bundle.updatedCursorsByType[hType.rawValue],
                   saved > nowSec - (65 * 86_400),
                   saved <= nowSec + 300 {
                    // Re-read last 20 minutes to never miss an in-progress sleep or boundary sample
                    return max(saved - 1200, nowSec - channelLookbackSec)
                }
                return nowSec - channelLookbackSec
            }()

            var prevCursor: Int64? = nil
            var prevHeaderTime: Int64? = nil
            var retriesForChannel = 0
            // Hardware Type 46 (skinTemperature) streams 30-min chunks (48/day): 512 chunks stopped after 10.6 days
            // (~19 days BEFORE TODAY on a 30d backfill!). Allow up to 2,500 chunks (>52 days) so Type 46 ALWAYS reaches TODAY.
            let maxChunks: Int = {
                switch hType {
                case .skinTemperature: return 2500
                case .hrvRmssd, .hrvSdnn: return 512
                case .stressAllDay, .activity: return 256
                default: return 64
                }
            }()

            for _ in 0..<maxChunks {
                guard !stopped, isAuthenticated, !Task.isCancelled else { break }
                let chunkResult = await fetchSingleGdspChunk(
                    typeCode: hType.rawValue,
                    sinceEpoch: cursor,
                    timeZone: tz,
                    prevCursor: prevCursor,
                    prevHeaderTime: prevHeaderTime
                )
                switch chunkResult {
                case .empty:
                    break
                case .fastRecharge:
                    onLog?("⚡ Helio en modo carga rápida: sincronización pausada (guardando datos ya descargados).")
                    pausedForFastRecharge = true
                    break
                case .failed(let reason):
                    if retriesForChannel < 1 && !stopped && isAuthenticated {
                        retriesForChannel += 1
                        onLog?("↻ \(hType.label): \(reason) — reintentando 1 vez…")
                        try? await Task.sleep(nanoseconds: 250_000_000)
                        continue
                    }
                    onLog?("ℹ \(hType.label): \(reason)")
                    break
                case .chunk(let payload, let headerTime, let sizeField):
                    retriesForChannel = 0
                    prevCursor = cursor
                    prevHeaderTime = headerTime
                    let nextCur = decodeAndAppend(
                        type: hType,
                        payload: payload,
                        headerTime: headerTime,
                        sizeField: sizeField,
                        into: &bundle
                    )
                    if let nextCur, nextCur > cursor, nextCur <= nowSec + 300 {
                        cursor = nextCur
                        bundle.updatedCursorsByType[hType.rawValue] = nextCur
                        continue
                    }
                }
                break
            }
            if pausedForFastRecharge { break }
        }

        // Query native morning Readiness (0x0049) and PAI/Exertion (0x0022) after GDSP chunks
        if !pausedForFastRecharge && !stopped && isAuthenticated {
            let since7d = nowSec - (7 * 86_400)
            if serviceList.has(HelioEndpoint.readiness) {
                _ = try? await request(
                    endpoint: HelioEndpoint.readiness,
                    payload: HelioReadinessCodec.versionRequest,
                    timeoutSeconds: 2.5,
                    matches: { $0.first == HelioReadinessCodec.opVersion + 1 }
                )
                if let rRep = try? await request(
                    endpoint: HelioEndpoint.readiness,
                    payload: HelioReadinessCodec.scoreRequest(sinceEpoch: since7d),
                    timeoutSeconds: 4.0,
                    matches: { $0.first == HelioReadinessCodec.opScore + 1 }
                ), let scores = HelioReadinessCodec.parseScores(rRep), !scores.isEmpty {
                    bundle.strapReadiness = scores
                    onStrapReadiness?(scores)
                }
            }
            if serviceList.has(HelioEndpoint.pai) {
                var paiVer = 0
                if let pVerRep = try? await request(
                    endpoint: HelioEndpoint.pai,
                    payload: HelioPaiCodec.versionRequest,
                    timeoutSeconds: 2.5,
                    matches: { $0.first == 0x01 }
                ), let v = HelioPaiCodec.parseVersion(pVerRep) {
                    paiVer = v
                }
                if paiVer >= 5,
                   let pRep = try? await request(
                        endpoint: HelioEndpoint.pai,
                        payload: HelioPaiCodec.query(sinceEpoch: since7d),
                        timeoutSeconds: 4.0,
                        matches: { $0.first == HelioPaiCodec.opReply }
                   ), let recs = HelioPaiCodec.parseChannelReply(pRep), !recs.isEmpty {
                    bundle.paiRecords.append(contentsOf: recs)
                    onPaiRecords?(recs)
                }
            }
        }

        guard !stopped else { return }
        lastDirectSyncDate = Date()
        onLog?("✓ Sync directa Helio: \(bundle.sleepResults.count) sueños · \(bundle.hrvRmssd.count) RMSSD · \(bundle.hrvSdnn.count) SDNN · \(bundle.stress.count) estrés · \(bundle.spo2.count) SpO₂ · \(bundle.breathRate.count) FR · \(bundle.skinTemp.count) temp · \(bundle.restingHr.count) FCR · \(bundle.activity.count) min FC · \(bundle.secHr.count) FC 1Hz · \(bundle.workoutSummaries.count) ent.")
        if bundle.totalRecords > 0 || !bundle.updatedCursorsByType.isEmpty {
            onHistoryBundleReady?(bundle)
        }
    }

    private enum GdspChunkOutcome {
        case empty
        case fastRecharge
        case failed(String)
        case chunk(payload: [UInt8], headerTime: Int64, sizeField: UInt32)
    }

    private func fetchSingleGdspChunk(
        typeCode: UInt8,
        sinceEpoch: Int64,
        timeZone: TimeZone,
        prevCursor: Int64?,
        prevHeaderTime: Int64?
    ) async -> GdspChunkOutcome {
        let startCmd = HelioGdspCodec.startFetch(typeCode: typeCode, sinceEpoch: sinceEpoch, timeZone: timeZone)
        guard let startMsg = await sendGdspCommand(startCmd, expectedOp: HelioGdspOp.start, timeoutSeconds: 18.0) else {
            await sendGdspAck(status: 4)
            return .failed("sin respuesta START")
        }
        guard case .startReply(let status, let size, let headerTimeOpt, let isCompressed) = startMsg else {
            await sendGdspAck(status: 4)
            return .failed("respuesta START inesperada")
        }
        if status == HelioGdspOp.statusFastRecharge {
            await sendGdspAck(status: status)
            return .fastRecharge
        }
        if status != HelioGdspOp.statusSuccess {
            await sendGdspAck(status: status)
            return .empty
        }
        if size == 0 {
            await sendGdspAck(status: HelioGdspOp.statusSuccess)
            return .empty
        }
        guard let headerTime = headerTimeOpt else {
            await sendGdspAck(status: 4)
            return .failed("sin cabecera temporal")
        }
        if let pCur = prevCursor, let pHdr = prevHeaderTime, sinceEpoch != pCur, headerTime <= pHdr {
            await sendGdspAck(status: HelioGdspOp.statusCyclicSync)
            return .empty
        }

        // TRANSFER (`0x02`) & collect indexed packets from HUAMI(0005) until `10 02` arrives on 0x004B
        gdspData0005Queue.drain()
        let histQ = queue(for: HelioEndpoint.history)
        histQ.drain()
        do {
            try await send(endpoint: HelioEndpoint.history, payload: HelioGdspCodec.transfer(), wantReply: true)
        } catch {
            await sendGdspAck(status: 4)
            return .failed("error enviando TRANSFER")
        }

        var wire: [UInt8] = []
        wire.reserveCapacity(Int(min(size, 65_536)))
        var lastIdx: Int = -1
        var lastPkt: [UInt8]? = nil
        var completeMsg: (status: UInt8, crc: UInt32?, extraCount: Int)? = nil
        var packetError: String? = nil

        // Rolling 6s inactivity deadline (extended on every 0005 packet!) with 90s overall cap for big 14d activity chunks
        let hardDeadline = Date().addingTimeInterval(90.0)
        var idleDeadline = Date().addingTimeInterval(8.0)
        while completeMsg == nil && packetError == nil && Date() < idleDeadline && Date() < hardDeadline && !stopped {
            // Drain any buffered 0005 data packets first
            var gotPacket = false
            while let pkt = gdspData0005Queue.popBuffered() {
                gotPacket = true
                if !ingestData0005Packet(pkt, wire: &wire, lastIdx: &lastIdx, lastPkt: &lastPkt) {
                    packetError = "salto de índice en paquete 0005"
                    break
                }
            }
            if gotPacket {
                idleDeadline = Date().addingTimeInterval(6.0)
            }
            if packetError != nil { break }

            // Check if 10 02 TransferComplete already arrived
            if let ctrlRaw = histQ.popBuffered() {
                let parsed = HelioGdspCodec.parse(ctrlRaw)
                if case .transferComplete(let st, let crc, let extraCnt) = parsed {
                    completeMsg = (st, crc, extraCnt)
                    break
                }
                continue
            }

            // Wait briefly for next 0005 packet or control reply
            if let pkt = await gdspData0005Queue.next(timeoutSeconds: 0.08) {
                idleDeadline = Date().addingTimeInterval(6.0)
                if !ingestData0005Packet(pkt, wire: &wire, lastIdx: &lastIdx, lastPkt: &lastPkt) {
                    packetError = "salto de índice en paquete 0005"
                    break
                }
            }
        }

        if let err = packetError {
            await sendGdspAck(status: 6)
            return .failed(err)
        }
        guard let done = completeMsg else {
            await sendGdspAck(status: 4)
            return .failed("timeout esperando fin de transferencia")
        }

        // Allow trailing 0005 packets racing just behind 10 02 (250 ms window)
        let trailEnd = Date().addingTimeInterval(0.25)
        while Date() < trailEnd && !stopped {
            if let pkt = await gdspData0005Queue.next(timeoutSeconds: 0.06) {
                if !ingestData0005Packet(pkt, wire: &wire, lastIdx: &lastIdx, lastPkt: &lastPkt) {
                    await sendGdspAck(status: 6)
                    return .failed("salto de índice en paquete final 0005")
                }
            } else {
                break
            }
        }

        // Verify CRC32 over raw wire bytes if present
        if done.status != HelioGdspOp.statusSuccess {
            await sendGdspAck(status: 4)
            return .failed("transferencia fallida (\(done.status))")
        }
        if let expectedCrc = done.crc, done.extraCount >= 4 {
            let computed = HelioCryptoPrimitives.crc32(wire)
            if computed != expectedCrc {
                await sendGdspAck(status: 8)
                return .failed("CRC-32 no coincide")
            }
        }

        // Inflate zlib if expansion[0] == 1
        let payload: [UInt8]
        if isCompressed {
            do {
                payload = try HelioCryptoPrimitives.inflateZlib(wire)
            } catch {
                await sendGdspAck(status: 13)
                return .failed("error zlib: \(error.localizedDescription)")
            }
        } else {
            payload = wire
        }

        // Zepp DATA_SIZE_MISMATCH check (status 14): inflated bytes must be >= START size (except types 60, 80, 84)
        let sizeUncheckedTypes: Set<UInt8> = [60, 80, 84]
        if !sizeUncheckedTypes.contains(typeCode) && UInt32(payload.count) < size {
            await sendGdspAck(status: HelioGdspOp.statusDataSizeMismatch)
            return .failed("tamaño insuficiente (\(payload.count) < \(size))")
        }

        await sendGdspAck(status: HelioGdspOp.statusSuccess)
        return .chunk(payload: payload, headerTime: headerTime, sizeField: size)
    }

    private func ingestData0005Packet(
        _ pkt: [UInt8],
        wire: inout [UInt8],
        lastIdx: inout Int,
        lastPkt: inout [UInt8]?
    ) -> Bool {
        guard !pkt.isEmpty else { return true }
        let idx = Int(pkt[0])
        if idx == lastIdx, let prev = lastPkt, prev == pkt {
            return true // duplicate packet ignored per spec
        }
        let expected = (lastIdx + 1) & 0xFF
        if idx == expected && (lastIdx >= 0 || idx == 0) {
            lastIdx = idx
            lastPkt = pkt
            if pkt.count > 1 {
                wire.append(contentsOf: pkt[1...])
            }
            return true
        }
        return false
    }

    private func sendGdspCommand(_ cmd: [UInt8], expectedOp: UInt8, timeoutSeconds: Double) async -> HelioGdspMessage? {
        guard !cmd.isEmpty else { return nil }
        let histQ = queue(for: HelioEndpoint.history)
        histQ.drain()
        do {
            try await send(endpoint: HelioEndpoint.history, payload: cmd, wantReply: true)
        } catch {
            return nil
        }
        let deadline = Date().addingTimeInterval(timeoutSeconds)
        while Date() < deadline && !stopped {
            let rem = max(deadline.timeIntervalSinceNow, 0.1)
            guard let raw = await histQ.next(timeoutSeconds: rem) else { return nil }
            let msg = HelioGdspCodec.parse(raw)
            switch msg {
            case .versionReply where expectedOp == HelioGdspOp.queryVersion: return msg
            case .startReply where expectedOp == HelioGdspOp.start: return msg
            case .transferComplete where expectedOp == HelioGdspOp.transfer: return msg
            case .ackReply where expectedOp == HelioGdspOp.ack: return msg
            case .dataAvailable: continue
            default: continue
            }
        }
        return nil
    }

    private func sendGdspAck(status: UInt8) async {
        _ = await sendGdspCommand(HelioGdspCodec.ack(status: status), expectedOp: HelioGdspOp.ack, timeoutSeconds: 4.0)
    }

    private func decodeAndAppend(
        type: HelioHistoryType,
        payload: [UInt8],
        headerTime: Int64,
        sizeField: UInt32,
        into bundle: inout HelioDirectSyncBundle
    ) -> Int64? {
        switch type {
        case .activity:
            let r = HelioHistoryParsers.parseActivity(
                payload: payload,
                headerTime: headerTime,
                sizeField: sizeField,
                recordSizeOverride: deviceFeatures?.activityRecordSize
            )
            bundle.activity.append(contentsOf: r.records)
            return r.nextCursor
        case .sportSummary:
            let r = HelioExtendedGdspParsers.parseWorkoutSummary(payload: payload, headerTime: headerTime)
            if let rec = r.record { bundle.workoutSummaries.append(rec) }
            return r.nextCursor
        case .sportDetail:
            if let det = HelioExtendedGdspParsers.parseWorkoutDetail(payload: payload, trackId: headerTime) {
                bundle.workoutDetails.append(det)
            }
            return headerTime + 1
        case .pai:
            let r = HelioExtendedGdspParsers.parsePai(payload: payload)
            bundle.paiRecords.append(contentsOf: r.records)
            return r.nextCursor
        case .stressSingle:
            let r = HelioExtendedGdspParsers.parseStressSingle(payload: payload)
            bundle.stress.append(contentsOf: r.records)
            return r.nextCursor
        case .sleepResult:
            let r = HelioHistoryParsers.parseSleepResult(payload: payload)
            bundle.sleepResults.append(contentsOf: r.records)
            return r.nextCursor
        case .hrvRmssd:
            let r = HelioHistoryParsers.parseHrvRmssd(payload: payload)
            bundle.hrvRmssd.append(contentsOf: r.records)
            return r.nextCursor
        case .hrvSdnn:
            let r = HelioHistoryParsers.parseHrvSdnn(payload: payload)
            bundle.hrvSdnn.append(contentsOf: r.records)
            return r.nextCursor
        case .spo2Single:
            let r = HelioHistoryParsers.parseSpo2Single(
                payload: payload,
                headerTime: headerTime,
                versionedOverride: deviceFeatures?.isSpo2Versioned
            )
            bundle.spo2.append(contentsOf: r.records)
            return r.nextCursor
        case .spo2Sleep:
            let r = HelioHistoryParsers.parseSpo2Sleep(
                payload: payload,
                headerTime: headerTime,
                versionedOverride: deviceFeatures?.isSpo2Versioned
            )
            bundle.spo2.append(contentsOf: r.records)
            return r.nextCursor
        case .sleepBreathRate:
            let r = HelioHistoryParsers.parseSleepBreathRate(payload: payload)
            bundle.breathRate.append(contentsOf: r.records)
            return r.nextCursor
        case .skinTemperature:
            let r = HelioHistoryParsers.parseSkinTemperature(payload: payload, headerTime: headerTime)
            bundle.skinTemp.append(contentsOf: r.records)
            return r.nextCursor
        case .restingHr:
            let r = HelioHistoryParsers.parseRestingHr(payload: payload)
            bundle.restingHr.append(contentsOf: r.records)
            return r.nextCursor
        case .sportEffect:
            let r = HelioExtendedGdspParsers.parseSportEffect(payload: payload, headerTime: headerTime)
            bundle.sportEffects.append(contentsOf: r.records)
            return r.nextCursor
        case .dailyMaxHr:
            let r = HelioExtendedGdspParsers.parseDailyMaxHr(payload: payload)
            bundle.dailyMaxHr.append(contentsOf: r.records)
            return r.nextCursor
        case .recoveryHr:
            let r = HelioExtendedGdspParsers.parseRecoveryHr(payload: payload)
            bundle.recoveryHr.append(contentsOf: r.records)
            return r.nextCursor
        case .osaResult:
            let r = HelioExtendedGdspParsers.parseOsaResult(payload: payload)
            bundle.osaResults.append(contentsOf: r.records)
            return r.nextCursor
        case .secHr:
            let r = HelioExtendedGdspParsers.parseSecondHr(payload: payload)
            bundle.secHr.append(contentsOf: r.records)
            return r.nextCursor
        case .restHrRealtime:
            let r = HelioHistoryParsers.parseRestHrRealtime(payload: payload)
            bundle.restingHr.append(contentsOf: r.records)
            return r.nextCursor
        case .secHrV2:
            let r = HelioExtendedGdspParsers.parseSecondHrV2(payload: payload)
            bundle.secHr.append(contentsOf: r.records)
            return r.nextCursor
        case .stressAllDay:
            let r = HelioHistoryParsers.parseStressAllDay(payload: payload, headerTime: headerTime)
            bundle.stress.append(contentsOf: r.records)
            return r.nextCursor
        case .todayActivityExtended:
            let r = HelioHistoryParsers.parseTodayActivityExtended(payload: payload, headerTime: headerTime)
            bundle.todayExt.append(contentsOf: r.records)
            return r.nextCursor
        }
    }

    // MARK: - Serialized Chunked Channel Send & Request

    private func send(endpoint: UInt16, payload: [UInt8], wantReply: Bool) async throws {
        guard !stopped else { throw SessionError.disconnected }
        try await txLock.withLock {
            let status = try await self.sendOnceLocked(endpoint: endpoint, payload: payload, wantReply: wantReply)
            if status == HelioAckStatus.packetLost {
                _ = try await self.sendOnceLocked(endpoint: endpoint, payload: payload, wantReply: wantReply)
            }
        }
    }

    private func sendOnceLocked(endpoint: UInt16, payload: [UInt8], wantReply: Bool) async throws -> UInt8? {
        guard !stopped else { throw SessionError.disconnected }
        let sid = nextSessionId
        nextSessionId = sid &+ 1
        let shouldEncrypt = (cipher != nil)
            && (channelVersion?.encryptEnable == true)
            && serviceList.requiresEncryption(endpoint)
        let body: [UInt8]
        if shouldEncrypt, let c = cipher {
            body = try c.encrypt(sessionId: sid, payload: payload)
        } else {
            body = payload
        }
        let needsAck = wantReply || shouldEncrypt
        let chunks = HelioChunkCodec.buildChunks(
            endpoint: endpoint,
            sessionId: sid,
            data: body,
            plainLength: payload.count,
            encrypted: shouldEncrypt,
            payloadMtu: payloadMtu,
            wantReply: needsAck
        )

        if shouldEncrypt && awaitEncryptedAcks {
            control0016Queue.drain()
        }
        let lastIdx = chunks.count - 1
        var finalAckStatus: UInt8? = nil
        for (idx, chunk) in chunks.enumerated() {
            guard !stopped else { throw SessionError.disconnected }
            writeControl0016?(chunk)
            let isWindowBoundary = ((idx + 1) % HelioChunkCodec.replyFrequency == 0) && (idx < lastIdx)
            if isWindowBoundary && shouldEncrypt && awaitEncryptedAcks {
                // Multi-chunk (>16 chunks): await intermediate window ACK so we never overrun strap buffers or pollute queue!
                let winDeadline = Date().addingTimeInterval(2.5)
                let expectedChunkIdx = UInt8(truncatingIfNeeded: idx)
                while Date() < winDeadline && !stopped {
                    let rem = max(winDeadline.timeIntervalSinceNow, 0.05)
                    guard let pkt = await control0016Queue.next(timeoutSeconds: rem) else { break }
                    if let ack = HelioChunkCodec.parseDeviceAck(pkt), ack.sessionId == sid {
                        if ack.status == HelioAckStatus.packetLost {
                            return ack.status
                        }
                        if ack.chunkIndex == expectedChunkIdx || ack.status == HelioAckStatus.success {
                            break
                        }
                    }
                }
            } else if idx < lastIdx {
                try? await Task.sleep(nanoseconds: 12_000_000) // 12 ms inter-chunk pacing for CoreBluetooth TX queue
            }
        }

        guard shouldEncrypt && awaitEncryptedAcks else { return nil }
        let expectedFinalChunkIdx = UInt8(truncatingIfNeeded: lastIdx)
        let deadline = Date().addingTimeInterval(2.5)
        while Date() < deadline && !stopped {
            let rem = max(deadline.timeIntervalSinceNow, 0.05)
            guard let pkt = await control0016Queue.next(timeoutSeconds: rem) else { break }
            if let ack = HelioChunkCodec.parseDeviceAck(pkt), ack.sessionId == sid {
                if ack.status == HelioAckStatus.packetLost {
                    consecutiveAckTimeouts = 0
                    return ack.status
                }
                if chunks.count <= 1 || ack.chunkIndex == expectedFinalChunkIdx {
                    consecutiveAckTimeouts = 0
                    finalAckStatus = ack.status
                    break
                }
            }
        }
        if let finalAckStatus {
            return finalAckStatus
        }
        consecutiveAckTimeouts += 1
        if consecutiveAckTimeouts >= 3 {
            awaitEncryptedAcks = false
        }
        return nil
    }

    private func request(
        endpoint: UInt16,
        payload: [UInt8],
        timeoutSeconds: Double,
        wantReply: Bool = true,
        matches: ([UInt8]) -> Bool = { _ in true }
    ) async throws -> [UInt8] {
        let q = queue(for: endpoint)
        q.drain()
        try await send(endpoint: endpoint, payload: payload, wantReply: wantReply)
        let deadline = Date().addingTimeInterval(timeoutSeconds)
        while Date() < deadline && !stopped {
            let rem = max(deadline.timeIntervalSinceNow, 0.05)
            guard let msg = await q.next(timeoutSeconds: rem) else { break }
            if matches(msg) { return msg }
        }
        throw SessionError.timeout(String(format: "endpoint 0x%04X", endpoint))
    }
}
