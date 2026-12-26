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

    // Outbound telemetry & sync callbacks
    var onAuthenticated: (() -> Void)?
    var onAuthRejected: ((String, Bool) -> Void)? // (message, isPermanentKeyError)
    var onSupportsMotorVibrateChanged: ((Bool) -> Void)?
    var onBattery: ((Int, Bool?) -> Void)?
    var onLiveHr: ((Int) -> Void)?
    var onRealtimeSteps: ((HelioStepTotals) -> Void)?
    var onSyncStateChanged: ((Bool, String?) -> Void)?
    var onHistoryBundleReady: ((HelioDirectSyncBundle) -> Void)?
    var onLog: ((String) -> Void)?

    private(set) var isAuthenticated: Bool = false
    private(set) var isPostAuthReady: Bool = false
    private(set) var isSyncingHistory: Bool = false
    private(set) var supportsMotorVibrate: Bool = false
    private(set) var lastDirectSyncDate: Date? = nil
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
        // Unsolicited realtime steps push on 0x0016
        if msg.endpoint == HelioEndpoint.realtimeActivity, let st = HelioStepTotals.parseMessage(msg.payload) {
            onRealtimeSteps?(st)
        }
        queue(for: msg.endpoint).push(msg.payload)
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
        isAuthenticated = false
        isPostAuthReady = false
        channelLiveHrActive = false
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

        // 2. Sync phone wall-clock time to strap (0x0047)
        if serviceList.has(HelioEndpoint.time) {
            _ = try? await request(
                endpoint: HelioEndpoint.time,
                payload: HelioTimeSyncCodec.setRequest(),
                timeoutSeconds: 3.0,
                matches: { $0.first == 0x06 }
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
            ), let totals = HelioStepTotals.parseMessage(sReply) {
                onRealtimeSteps?(totals)
            }
            try? await send(endpoint: HelioEndpoint.realtimeActivity, payload: HelioStepTotals.notifyOnRequest, wantReply: false)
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
            let buzzNs: UInt64 = high ? 1_400_000_000 : 750_000_000
            findDeviceStopTask?.cancel()
            findDeviceStopTask = Task { @MainActor [weak self] in
                guard let self else { return }
                try? await self.send(endpoint: HelioEndpoint.findDevice, payload: HelioFindDeviceCodec.buzz, wantReply: false)
                try? await Task.sleep(nanoseconds: buzzNs)
                guard !Task.isCancelled, !self.stopped, self.isAuthenticated else { return }
                try? await self.send(endpoint: HelioEndpoint.findDevice, payload: HelioFindDeviceCodec.stop, wantReply: false)
            }
            return true
        }
        return false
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
        let tz = TimeZone.current
        var bundle = HelioDirectSyncBundle()
        bundle.updatedCursorsByType = savedCursors

        let plan: [HelioHistoryType] = HelioHistoryType.syncPlanOrder.filter { hType in
            if let adv = advertisedTypes, !adv.isEmpty {
                return adv.contains(hType.rawValue)
            }
            return true
        }

        onLog?("📥 Iniciando descarga directa Helio (\(plan.count) canales históricos)…")

        var pausedForFastRecharge = false
        for hType in plan {
            guard !stopped, isAuthenticated, !Task.isCancelled else { break }
            onSyncStateChanged?(true, "Descargando \(hType.label)…")

            var cursor: Int64 = {
                if !fullResync,
                   let saved = bundle.updatedCursorsByType[hType.rawValue],
                   saved > nowSec - (45 * 86_400),
                   saved <= nowSec + 300 {
                    // Re-read last 20 minutes to never miss an in-progress sleep or boundary sample
                    return max(saved - 1200, nowSec - defaultLookbackSec)
                }
                return nowSec - defaultLookbackSec
            }()

            var prevCursor: Int64? = nil
            var prevHeaderTime: Int64? = nil
            var retriesForChannel = 0
            let maxChunks = 48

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

        guard !stopped else { return }
        lastDirectSyncDate = Date()
        onLog?("✓ Sync directa Helio: \(bundle.sleepResults.count) sueños · \(bundle.hrvRmssd.count) RMSSD · \(bundle.hrvSdnn.count) SDNN · \(bundle.stress.count) estrés · \(bundle.spo2.count) SpO₂ · \(bundle.breathRate.count) FR · \(bundle.skinTemp.count) temp · \(bundle.restingHr.count) FCR · \(bundle.activity.count) min FC.")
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
            let r = HelioHistoryParsers.parseActivity(payload: payload, headerTime: headerTime, sizeField: sizeField)
            bundle.activity.append(contentsOf: r.records)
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
            let r = HelioHistoryParsers.parseSpo2Single(payload: payload, headerTime: headerTime)
            bundle.spo2.append(contentsOf: r.records)
            return r.nextCursor
        case .spo2Sleep:
            let r = HelioHistoryParsers.parseSpo2Sleep(payload: payload, headerTime: headerTime)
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
        case .restHrRealtime:
            let r = HelioHistoryParsers.parseRestHrRealtime(payload: payload)
            bundle.restingHr.append(contentsOf: r.records)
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
        for (idx, chunk) in chunks.enumerated() {
            guard !stopped else { throw SessionError.disconnected }
            writeControl0016?(chunk)
            if idx + 1 < chunks.count {
                try? await Task.sleep(nanoseconds: 12_000_000) // 12 ms inter-chunk pacing for CoreBluetooth TX queue
            }
        }

        guard shouldEncrypt && awaitEncryptedAcks else { return nil }
        let deadline = Date().addingTimeInterval(2.5)
        while Date() < deadline && !stopped {
            let rem = max(deadline.timeIntervalSinceNow, 0.05)
            guard let pkt = await control0016Queue.next(timeoutSeconds: rem) else { break }
            if let ack = HelioChunkCodec.parseDeviceAck(pkt), ack.sessionId == sid {
                consecutiveAckTimeouts = 0
                return ack.status
            }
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
