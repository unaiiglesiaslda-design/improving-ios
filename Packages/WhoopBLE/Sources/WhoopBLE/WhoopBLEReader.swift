import Foundation
import CoreBluetooth
import Combine
import WhoopProtocol

/// One decoded reading emitted by `WhoopBLEReader` — pure data, no persistence or UI.
public enum WhoopReading {
    /// Standard BLE Heart Rate Measurement (`0x2A37`).
    /// On WHOOP 5/MG, `rrMs` already accounts for the firmware millisecond quirk (`rrRawTicks`).
    case standardHeartRate(bpm: Int, rrMs: [Int], contact: StandardHRContact, timestamp: Date)
    /// Standard BLE Battery Level (`0x2A19`) or custom battery reply.
    case battery(percent: Int, millivolts: Int?, charging: Bool?, timestamp: Date)
    /// Decoded live WHOOP custom-service frame (`parseFrame` + `extractStreams`).
    case liveFrame(frame: ParsedFrame, streams: Streams)
    /// One historical offload chunk collected between `HISTORY_START` and `HISTORY_END`.
    /// Call `ackHistoricalChunk(endData:)` after consuming/saving this chunk so the strap
    /// advances its trim pointer safely.
    case historicalChunk(unix: UInt32, trimCursor: UInt32, endData: [UInt8], streams: Streams)
    /// Strap signalled `HISTORY_COMPLETE`.
    case historicalComplete
    /// Raw Device Information Service value (`0x2A24` model, `0x2A25` serial, `0x2A27` hwRev).
    case deviceInfo(model: String?, serial: String?, hardwareRevision: String?)
    /// Diagnostic / lifecycle log message.
    case log(String)
}

/// Pure CoreBluetooth reader for WHOOP 4.0 (`6108…`) and WHOOP 5.0 / MG (`fd4b…`) straps.
///
/// Handles scanning, connecting, family-aware handshake (WHOOP 4.0 confirmed-write bond vs.
/// WHOOP 5.0/MG static `CLIENT_HELLO`), notification subscriptions, fragment reassembly,
/// CRC-gated decoding via `WhoopProtocol`, standard `0x2A37`/`0x2A19` parsing, and
/// resumable historical offload with explicit safe-trim acknowledgement.
///
/// No UI, no database, and no analytics — consume `readings` or `@Published` properties.
@MainActor
public final class WhoopBLEReader: NSObject, ObservableObject {

    public enum ConnectionState: String, Equatable {
        case idle
        case scanning
        case connecting
        case discovering
        case ready
        case disconnected
    }

    // Standard SIG UUIDs
    public static let heartRateServiceUUID      = CBUUID(string: "180D")
    public static let heartRateMeasurementUUID  = CBUUID(string: "2A37")
    public static let batteryServiceUUID        = CBUUID(string: "180F")
    public static let batteryLevelUUID          = CBUUID(string: "2A19")
    public static let deviceInfoServiceUUID     = CBUUID(string: "180A")
    public static let disModelNumberUUID        = CBUUID(string: "2A24")
    public static let disSerialNumberUUID       = CBUUID(string: "2A25")
    public static let disHardwareRevisionUUID   = CBUUID(string: "2A27")

    // Published live state
    @Published public private(set) var connectionState: ConnectionState = .idle
    @Published public private(set) var bluetoothState: CBManagerState = .unknown
    @Published public private(set) var connectedModel: WhoopModel?
    @Published public private(set) var strapName: String?
    @Published public private(set) var latestHeartRate: Int?
    @Published public private(set) var latestBatteryPercent: Int?
    @Published public private(set) var isOffloadingHistory: Bool = false
    @Published public private(set) var firmwareVersion: String?
    @Published public private(set) var strapClockDriftSeconds: Int?
    @Published public private(set) var backlogPagesBehind: Int?
    @Published public private(set) var autoReconnectEnabled: Bool = true
    @Published public private(set) var lastKnownStrapUUID: String?

    /// Stream of all decoded readings from the strap.
    public let readings: AsyncStream<WhoopReading>
    private let continuation: AsyncStream<WhoopReading>.Continuation

    private static let lastStrapUUIDKey = "improving_last_whoop_peripheral_uuid_v1"
    private static let restoreIdentifier = "com.improving.whoop.ble.central.v1"

    private struct QueuedWrite {
        let bytes: [UInt8]
        let withResponse: Bool
        let label: String
    }

    private var central: CBCentralManager!
    private var peripheral: CBPeripheral?
    private var commandCharacteristic: CBCharacteristic?
    private var targetModel: WhoopModel = .whoop4
    private var activeFamily: DeviceFamily = .whoop4
    private var reassembler = Reassembler(family: .whoop4)
    private var commandSeq: UInt8 = 1
    private var bondProbeSent = false
    private var connectHandshakeDone = false
    private var gotClockReplyThisLink = false
    private var gotDataRangeReplyThisLink = false
    private var autoOffloadDispatchedThisLink = false
    private var userRequestedDisconnect = false
    private var reconnectAttemptCount = 0
    private var pendingHistoryFrames: [ParsedFrame] = []
    private var commandQueue: [QueuedWrite] = []
    private var isWriteInFlight = false
    private var writeWatchdogTask: Task<Void, Never>?
    private var pendingAutoOffloadTask: Task<Void, Never>?
    private var reconnectTask: Task<Void, Never>?
    private var disModel: String?
    private var disSerial: String?
    private var disHardwareRev: String?
    private var sessionDeviceClockRef: Int?
    private var sessionWallClockRef: Int?
    private var sessionOldestUnix: Int?
    private var sessionNewestUnix: Int?

    /// Number of serialized BLE writes currently queued behind the in-flight command.
    public var pendingQueuedCommandCount: Int { commandQueue.count }

    public override init() {
        var cont: AsyncStream<WhoopReading>.Continuation!
        self.readings = AsyncStream<WhoopReading> { cont = $0 }
        self.continuation = cont
        self.lastKnownStrapUUID = UserDefaults.standard.string(forKey: Self.lastStrapUUIDKey)
        super.init()
        #if os(iOS)
        self.central = CBCentralManager(
            delegate: self,
            queue: .main,
            options: [CBCentralManagerOptionRestoreIdentifierKey: Self.restoreIdentifier]
        )
        #else
        self.central = CBCentralManager(delegate: self, queue: .main)
        #endif
    }

    deinit {
        writeWatchdogTask?.cancel()
        pendingAutoOffloadTask?.cancel()
        reconnectTask?.cancel()
        continuation.finish()
    }

    // MARK: - Public Controls

    /// Start scanning for a WHOOP strap (scans both 4.0 and 5.0/MG custom services if `model` is nil).
    /// Checks already-known/bonded peripherals first for instant reconnect before scanning the air.
    public func startScanning(for model: WhoopModel? = nil) {
        if let model { targetModel = model }
        userRequestedDisconnect = false
        autoReconnectEnabled = true
        reconnectAttemptCount = 0
        reconnectTask?.cancel()

        guard central.state == .poweredOn else {
            emit(.log("Bluetooth not powered on (state=\(central.state.rawValue))"))
            return
        }

        // Fast-path: check if iOS already holds our bonded strap connected or known by UUID
        if attemptFastReconnect(for: model ?? targetModel) {
            return
        }

        let services: [CBUUID] = model.map { [$0.scanService] } ?? [
            WhoopModel.whoop4.scanService,
            WhoopModel.whoop5mg.scanService,
        ]
        connectionState = .scanning
        central.scanForPeripherals(withServices: services, options: [
            CBCentralManagerScanOptionAllowDuplicatesKey: false,
        ])
        emit(.log("Scanning for WHOOP services: \(services.map(\.uuidString).joined(separator: ", "))"))
    }

    /// Reconnects silently to the last paired WHOOP strap (if known) when Bluetooth is powered on.
    @discardableResult
    public func reconnectLastStrapIfKnown(model: WhoopModel? = nil) -> Bool {
        if let model { targetModel = model }
        guard autoReconnectEnabled, !userRequestedDisconnect else { return false }
        guard central.state == .poweredOn else { return false }
        guard connectionState == .idle || connectionState == .disconnected else { return false }
        return attemptFastReconnect(for: model ?? targetModel)
    }

    public func stopScanning() {
        central.stopScan()
        if connectionState == .scanning { connectionState = .idle }
    }

    public func disconnect() {
        userRequestedDisconnect = true
        autoReconnectEnabled = false
        reconnectTask?.cancel()
        central.stopScan()
        if let p = peripheral {
            central.cancelPeripheralConnection(p)
        }
        resetLinkState()
        connectionState = .disconnected
    }

    /// Forget the cached peripheral UUID so the next scan pairs fresh.
    public func forgetPairedStrap() {
        UserDefaults.standard.removeObject(forKey: Self.lastStrapUUIDKey)
        lastKnownStrapUUID = nil
        disconnect()
    }

    /// Send a safe, curated `WhoopCommand` framed for the connected strap family (4.0 CRC8 vs 5/MG puffin CRC16).
    /// All writes are strictly serialized (1 in-flight write at a time) so WHOOP 4.0 never drops back-to-back GATT commands.
    public func sendCommand(_ command: WhoopCommand, payload: [UInt8] = [0x00], withResponse: Bool = true) {
        guard peripheral != nil, commandCharacteristic != nil else {
            emit(.log("Cannot send \(command.label): not connected"))
            return
        }
        let seq = nextSeq()
        let bytes: [UInt8]
        switch activeFamily {
        case .whoop4:
            bytes = command.frame(seq: seq, payload: payload)
        case .whoop5:
            bytes = puffinCommandFrame(cmd: command.rawValue, seq: seq, payload: payload)
        }
        enqueueWrite(bytes, withResponse: withResponse, label: command.label)
    }

    /// Toggle realtime custom-service HR streaming on the strap.
    public func setRealtimeHR(enabled: Bool) {
        sendCommand(.toggleRealtimeHR, payload: [enabled ? 0x01 : 0x00])
    }

    /// Ask the strap for its stored historical record range (`GET_DATA_RANGE`).
    public func requestDataRange() {
        sendCommand(.getDataRange, payload: [0x00])
    }

    /// Start draining banked historical biometric data from the strap (`SEND_HISTORICAL_DATA`).
    public func requestHistoricalData() {
        pendingHistoryFrames.removeAll(keepingCapacity: true)
        isOffloadingHistory = true
        sendCommand(.sendHistoricalData, payload: [0x00])
    }

    /// Acknowledge a historical chunk (`HISTORICAL_DATA_RESULT`) ONLY AFTER you have durably saved it.
    /// This advances the strap's trim cursor so the strap may free those banked records.
    public func ackHistoricalChunk(endData: [UInt8]) {
        guard endData.count >= 8 else { return }
        let payload: [UInt8] = [0x01] + Array(endData.prefix(8))
        sendCommand(.historicalDataResult, payload: payload, withResponse: true)
    }

    /// Ask the strap to abort an in-progress historical offload without trimming unacked chunks.
    public func abortHistoricalData() {
        isOffloadingHistory = false
        pendingHistoryFrames.removeAll()
        sendCommand(.abortHistoricalTransmits, payload: [0x00])
    }

    /// Trigger a short, reversible haptic vibration test on the connected strap.
    public func sendHapticTest() {
        guard peripheral != nil, commandCharacteristic != nil else {
            emit(.log("No se pudo vibrar: WHOOP no conectada"))
            return
        }
        switch activeFamily {
        case .whoop4:
            sendCommand(.runHapticsPattern, payload: [0x02, 0x03, 0x00, 0x00, 0x00])
            emit(.log("Vibración de prueba enviada a WHOOP 4.0"))
        case .whoop5:
            let bytes = puffinCommandFrame(
                cmd: 19,
                seq: nextSeq(),
                payload: MaverickHaptics.notificationBuzz(loops: 2)
            )
            enqueueWrite(bytes, withResponse: true, label: "Maverick Haptic Buzz")
            emit(.log("Vibración de prueba enviada a WHOOP 5.0 / MG"))
        }
    }

    /// Enable or disable standard BLE 0x180D Heart Rate broadcast so the WHOOP strap can also stream HR
    /// to cycling computers, treadmills, or other BLE receivers.
    public func setBroadcastHR(enabled: Bool) {
        switch activeFamily {
        case .whoop4:
            sendCommand(.toggleGenericHRProfile, payload: [enabled ? 0x01 : 0x00])
            emit(.log("Emisión FC BLE estándar \(enabled ? "activada" : "desactivada") en WHOOP 4.0"))
        case .whoop5:
            let payload: [UInt8] = [0x01] + Whoop5Config.deviceConfigBody(
                name: "whoop_live_hr_in_adv_ind_pkt",
                value: enabled ? 0x31 : 0x30
            )
            sendCommand(.setDeviceConfig, payload: payload)
            emit(.log("Emisión FC BLE estándar \(enabled ? "activada" : "desactivada") en WHOOP 5.0 / MG"))
        }
    }

    /// Arm the strap's native firmware haptic wake alarm using the hardware-confirmed payload for the active family.
    /// Returns false if not connected or if the target date is in the past.
    @discardableResult
    public func armStrapAlarm(wakeDate: Date) -> Bool {
        guard connectionState == .ready, commandCharacteristic != nil else { return false }
        let nowSec = Date().timeIntervalSince1970
        let targetSec = wakeDate.timeIntervalSince1970
        guard targetSec > nowSec + 30 else { return false }

        switch activeFamily {
        case .whoop4:
            let epochU32 = UInt32(clamping: Int64(targetSec.rounded()))
            sendCommand(.setAlarmTime, payload: WhoopCommand.setAlarmPayload(epochSec: epochU32))
            if let drift = strapClockDriftSeconds, abs(drift) > 120 {
                emit(.log("Alarma WHOOP 4.0 armada (aviso: desfase reloj interno \(drift)s — mantén alarma de respaldo)"))
            } else {
                emit(.log("Alarma háptica armada en firmware WHOOP 4.0"))
            }
            return true
        case .whoop5:
            let wakeMs = Int64((targetSec * 1000.0).rounded())
            sendCommand(.setAlarmTime, payload: AlarmPayload.setAlarmRev4(wakeEpochMs: wakeMs))
            emit(.log("Alarma háptica armada en firmware WHOOP 5.0 / MG"))
            return true
        }
    }

    /// Cancel any armed firmware haptic alarm on the connected strap.
    public func disableStrapAlarm() {
        guard connectionState == .ready, commandCharacteristic != nil else { return }
        switch activeFamily {
        case .whoop4:
            sendCommand(.disableAlarm, payload: [0x01])
        case .whoop5:
            sendCommand(.disableAlarm, payload: AlarmPayload.disableRev2())
        }
        emit(.log("Alarma háptica desactivada en WHOOP"))
    }

    // MARK: - Internals (Serialized Write Queue + Auto-Reconnect + RTC-Gated Offload)

    private func enqueueWrite(_ bytes: [UInt8], withResponse: Bool, label: String) {
        commandQueue.append(QueuedWrite(bytes: bytes, withResponse: withResponse, label: label))
        drainCommandQueue()
    }

    private func drainCommandQueue() {
        guard !isWriteInFlight, !commandQueue.isEmpty else { return }
        guard let peripheral, let cmdChar = commandCharacteristic else {
            commandQueue.removeAll()
            return
        }
        let next = commandQueue.removeFirst()
        let writeType: CBCharacteristicWriteType = next.withResponse ? .withResponse : .withoutResponse
        if next.withResponse {
            isWriteInFlight = true
            writeWatchdogTask?.cancel()
            writeWatchdogTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                guard !Task.isCancelled, let self, self.isWriteInFlight else { return }
                self.isWriteInFlight = false
                self.emit(.log("BLE write timeout (\(next.label)); advancing queue"))
                self.drainCommandQueue()
            }
        }
        peripheral.writeValue(Data(next.bytes), for: cmdChar, type: writeType)
        if !next.withResponse {
            drainCommandQueue()
        }
    }

    private func completeInFlightWrite() {
        writeWatchdogTask?.cancel()
        writeWatchdogTask = nil
        isWriteInFlight = false
        drainCommandQueue()
    }

    @discardableResult
    private func attemptFastReconnect(for model: WhoopModel) -> Bool {
        // 1. Check peripherals already connected to iOS exposing WHOOP services
        let connected = central.retrieveConnectedPeripherals(withServices: [
            model.scanService,
            model.fallbackScanModel.scanService,
        ])
        if let existing = connected.first {
            connectPeripheral(existing, model: model, reason: "Reconnecting to already-connected strap")
            return true
        }
        // 2. Check our last bonded peripheral UUID
        if let uuidStr = lastKnownStrapUUID, let uuid = UUID(uuidString: uuidStr) {
            let known = central.retrievePeripherals(withIdentifiers: [uuid])
            if let saved = known.first {
                connectPeripheral(saved, model: model, reason: "Reconnecting to paired \(model.displayName)")
                return true
            }
        }
        return false
    }

    private func connectPeripheral(_ p: CBPeripheral, model: WhoopModel, reason: String) {
        connectedModel = model
        activeFamily = model.deviceFamily
        reassembler = Reassembler(family: activeFamily)
        strapName = p.name
        peripheral = p
        peripheral?.delegate = self
        connectionState = .connecting
        central.stopScan()
        central.connect(p, options: nil)
        emit(.log("\(reason): \(p.name ?? model.displayName)"))
    }

    private func scheduleAutoReconnectIfNeeded() {
        guard autoReconnectEnabled, !userRequestedDisconnect, central.state == .poweredOn else { return }
        let delaysSec: [UInt64] = [2, 5, 12, 25, 45]
        guard reconnectAttemptCount < delaysSec.count else {
            emit(.log("Auto-reconnect paused after \(delaysSec.count) attempts"))
            return
        }
        let delay = delaysSec[reconnectAttemptCount]
        reconnectAttemptCount += 1
        reconnectTask?.cancel()
        reconnectTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: delay * 1_000_000_000)
            guard !Task.isCancelled, let self else { return }
            guard self.connectionState == .disconnected || self.connectionState == .idle else { return }
            if !self.attemptFastReconnect(for: self.targetModel) {
                self.emit(.log("Auto-reconnect attempt \(self.reconnectAttemptCount): strap out of range"))
            }
        }
    }

    private func triggerGatedHistoricalOffloadIfReady() {
        guard connectHandshakeDone, !autoOffloadDispatchedThisLink, !isOffloadingHistory else { return }
        guard gotClockReplyThisLink && gotDataRangeReplyThisLink else { return }
        autoOffloadDispatchedThisLink = true
        pendingAutoOffloadTask?.cancel()
        pendingAutoOffloadTask = nil
        requestHistoricalData()
    }

    private func nextSeq() -> UInt8 {
        let s = commandSeq
        commandSeq = commandSeq &+ 1
        if commandSeq == 0 { commandSeq = 1 }
        return s
    }

    private func emit(_ reading: WhoopReading) {
        continuation.yield(reading)
    }

    private func resetLinkState() {
        writeWatchdogTask?.cancel()
        writeWatchdogTask = nil
        pendingAutoOffloadTask?.cancel()
        pendingAutoOffloadTask = nil
        commandQueue.removeAll()
        isWriteInFlight = false
        peripheral = nil
        commandCharacteristic = nil
        bondProbeSent = false
        connectHandshakeDone = false
        gotClockReplyThisLink = false
        gotDataRangeReplyThisLink = false
        autoOffloadDispatchedThisLink = false
        isOffloadingHistory = false
        pendingHistoryFrames.removeAll()
        disModel = nil
        disSerial = nil
        disHardwareRev = nil
        firmwareVersion = nil
        strapClockDriftSeconds = nil
        backlogPagesBehind = nil
        sessionDeviceClockRef = nil
        sessionWallClockRef = nil
        sessionOldestUnix = nil
        sessionNewestUnix = nil
    }

    private func runPostBondHandshake() {
        guard !connectHandshakeDone else { return }
        connectHandshakeDone = true
        reconnectAttemptCount = 0
        connectionState = .ready

        switch activeFamily {
        case .whoop4:
            sendCommand(.exitHighFreqSync, payload: [0x00])
            sendCommand(.getHelloHarvard, payload: [0x00])
            sendCommand(.reportVersionInfo, payload: [0x00])
            sendCommand(.getClock, payload: [0x00])
            sendCommand(.sendR10R11Realtime, payload: [0x00]) // stop ~2/s raw flood
            sendCommand(.toggleRealtimeHR, payload: [0x01])
            sendCommand(.getDataRange, payload: [0x00])
        case .whoop5:
            sendCommand(.getHello, payload: [0x01])
            sendCommand(.getBatteryLevel, payload: [0x00])
            sendCommand(.getClock, payload: [0x00])
            sendCommand(.toggleRealtimeHR, payload: [0x01])
            sendCommand(.getDataRange, payload: [0x00])
        }

        // Fallback safety timer: if firmware skips GET_CLOCK or GET_DATA_RANGE, still trigger offload after 2.4s!
        pendingAutoOffloadTask?.cancel()
        pendingAutoOffloadTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_400_000_000)
            guard !Task.isCancelled, let self else { return }
            guard self.connectHandshakeDone, !self.autoOffloadDispatchedThisLink, !self.isOffloadingHistory else { return }
            self.autoOffloadDispatchedThisLink = true
            self.requestHistoricalData()
        }
    }

    private func handleCompleteFrame(_ raw: [UInt8]) {
        let parsed = parseFrame(raw, family: activeFamily)
        guard parsed.ok else { return }

        let nowUnix = Int(Date().timeIntervalSince1970)

        // Capture strap RTC clock, firmware version, and GET_DATA_RANGE window before historical offload begins
        if parsed.typeName == "COMMAND_RESPONSE" {
            if let strapClock = parsed.parsed["clock"]?.intValue, strapClock > 0 {
                sessionDeviceClockRef = strapClock
                sessionWallClockRef = nowUnix
                strapClockDriftSeconds = nowUnix - strapClock
                gotClockReplyThisLink = true
                triggerGatedHistoricalOffloadIfReady()
            }
            if let fw = parsed.parsed["fw_harvard"]?.stringValue ?? parsed.parsed["fw_version"]?.stringValue {
                firmwareVersion = fw
            }
            let cmdOff = (activeFamily == .whoop5) ? 10 : 6
            if DataRange.acceptsReply(raw, cmdOff: cmdOff, opcode: WhoopCommand.getDataRange.rawValue, verdictOK: parsed.ok),
               !DataRange.isPendingResponse(raw, cmdOff: cmdOff) {
                sessionOldestUnix = DataRange.oldestUnix(from: raw)
                sessionNewestUnix = DataRange.newestUnix(from: raw, wallNowUnix: nowUnix, futureSkewSeconds: 86_400)
                if let behind = DataRange.pagesBehind(from: raw, cmdOff: cmdOff) {
                    backlogPagesBehind = behind
                }
                gotDataRangeReplyThisLink = true
                triggerGatedHistoricalOffloadIfReady()
            }
        }

        // Check historical metadata state machine (HISTORY_START / HISTORY_END / HISTORY_COMPLETE)
        if parsed.typeName == "METADATA" {
            switch classifyHistoricalMeta(parsed) {
            case .start:
                isOffloadingHistory = true
                pendingHistoryFrames.removeAll(keepingCapacity: true)
                return
            case .end(let unix, let trim):
                let chunk = pendingHistoryFrames
                pendingHistoryFrames.removeAll(keepingCapacity: true)
                let streams = extractHistoricalStreams(
                    chunk,
                    deviceClockRef: sessionDeviceClockRef ?? nowUnix,
                    wallClockRef: sessionWallClockRef ?? nowUnix,
                    family: activeFamily,
                    sessionOldestUnix: sessionOldestUnix,
                    sessionNewestUnix: sessionNewestUnix
                )
                // Extract the 8-byte ack block (WHOOP 4: frame[17..<25], WHOOP 5: frame[21..<29])
                let ackStart = (activeFamily == .whoop5) ? 21 : 17
                let endData = raw.count >= ackStart + 8 ? Array(raw[ackStart..<(ackStart + 8)]) : []
                emit(.historicalChunk(unix: unix, trimCursor: trim, endData: endData, streams: streams))
                return
            case .complete:
                isOffloadingHistory = false
                pendingHistoryFrames.removeAll()
                backlogPagesBehind = 0
                emit(.historicalComplete)
                return
            case .other:
                break
            }
        }

        if isOffloadingHistory && parsed.typeName == "HISTORICAL_DATA" {
            pendingHistoryFrames.append(parsed)
            return
        }

        let streams = extractStreams([parsed], deviceClockRef: nowUnix, wallClockRef: nowUnix, family: activeFamily)
        if let lastHR = streams.hr.last {
            latestHeartRate = lastHR.bpm
        }
        if let batt = streams.battery.last, let soc = batt.soc {
            latestBatteryPercent = Int(soc.rounded())
            emit(.battery(percent: Int(soc.rounded()), millivolts: batt.mv, charging: batt.charging, timestamp: Date()))
        }
        emit(.liveFrame(frame: parsed, streams: streams))
    }
}

// MARK: - CBCentralManagerDelegate

extension WhoopBLEReader: CBCentralManagerDelegate {
    nonisolated public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let state = central.state
        Task { @MainActor in
            self.bluetoothState = state
            if state == .poweredOn && self.autoReconnectEnabled && !self.userRequestedDisconnect {
                _ = self.reconnectLastStrapIfKnown()
            }
        }
    }

    #if os(iOS)
    nonisolated public func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
        let restored = (dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral]) ?? []
        guard let p = restored.first else { return }
        Task { @MainActor in
            self.peripheral = p
            self.peripheral?.delegate = self
            self.strapName = p.name
            let restoredModel = WhoopModel.persisted
            self.connectedModel = restoredModel
            self.activeFamily = restoredModel.deviceFamily
            self.reassembler = Reassembler(family: self.activeFamily)
            self.emit(.log("Restored background WHOOP BLE link: \(p.name ?? restoredModel.displayName)"))
            if p.state == .connected {
                self.connectionState = .discovering
                p.discoverServices([
                    self.activeFamily == .whoop5 ? WhoopModel.whoop5mg.scanService : WhoopModel.whoop4.scanService,
                    Self.heartRateServiceUUID,
                    Self.batteryServiceUUID,
                    Self.deviceInfoServiceUUID,
                ])
            } else {
                self.connectionState = .connecting
                central.connect(p, options: nil)
            }
        }
    }
    #endif

    nonisolated public func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        let serviceUUIDs = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID]) ?? []
        let uuidStrings = serviceUUIDs.map { $0.uuidString.lowercased() }
        Task { @MainActor in
            let detectedModel: WhoopModel
            if uuidStrings.contains(DeviceFamily.whoop5.serviceUUIDString) {
                detectedModel = .whoop5mg
            } else if uuidStrings.contains(DeviceFamily.whoop4.serviceUUIDString) {
                detectedModel = .whoop4
            } else {
                detectedModel = self.targetModel
            }
            self.connectPeripheral(peripheral, model: detectedModel, reason: "Connecting")
        }
    }

    nonisolated public func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        let idStr = peripheral.identifier.uuidString
        Task { @MainActor in
            UserDefaults.standard.set(idStr, forKey: Self.lastStrapUUIDKey)
            self.lastKnownStrapUUID = idStr
            self.connectionState = .discovering
            self.bondProbeSent = false
            self.connectHandshakeDone = false
            peripheral.discoverServices([
                self.activeFamily == .whoop5 ? WhoopModel.whoop5mg.scanService : WhoopModel.whoop4.scanService,
                Self.heartRateServiceUUID,
                Self.batteryServiceUUID,
                Self.deviceInfoServiceUUID,
            ])
        }
    }

    nonisolated public func centralManager(
        _ central: CBCentralManager,
        didDisconnectPeripheral peripheral: CBPeripheral,
        error: Error?
    ) {
        let msg = error?.localizedDescription
        Task { @MainActor in
            self.resetLinkState()
            self.connectionState = .disconnected
            self.emit(.log("Disconnected\(msg.map { ": \($0)" } ?? "")"))
            self.scheduleAutoReconnectIfNeeded()
        }
    }
}

// MARK: - CBPeripheralDelegate

extension WhoopBLEReader: CBPeripheralDelegate {
    nonisolated public func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard error == nil, let services = peripheral.services else { return }
        for service in services {
            peripheral.discoverCharacteristics(nil, for: service)
        }
    }

    nonisolated public func peripheral(
        _ peripheral: CBPeripheral,
        didDiscoverCharacteristicsFor service: CBService,
        error: Error?
    ) {
        guard error == nil, let chars = service.characteristics else { return }
        Task { @MainActor in
            let cmdUUID = CBUUID(string: self.activeFamily.commandCharacteristicUUIDString)
            for c in chars {
                if c.uuid == cmdUUID {
                    self.commandCharacteristic = c
                } else if c.properties.contains(.notify) || c.properties.contains(.indicate) {
                    peripheral.setNotifyValue(true, for: c)
                }

                if c.uuid == Self.batteryLevelUUID
                    || c.uuid == Self.disModelNumberUUID
                    || c.uuid == Self.disSerialNumberUUID
                    || c.uuid == Self.disHardwareRevisionUUID {
                    peripheral.readValue(for: c)
                }
            }

            if self.commandCharacteristic != nil, !self.bondProbeSent, !self.connectHandshakeDone {
                self.bondProbeSent = true
                switch self.activeFamily {
                case .whoop4:
                    // Trigger OS bond via one confirmed GET_BATTERY_LEVEL write on 61080002 (serialized via queue).
                    let bondProbe = WhoopCommand.getBatteryLevel.frame(seq: self.nextSeq(), payload: [0x00])
                    self.enqueueWrite(bondProbe, withResponse: true, label: "WHOOP 4.0 Bond Probe")
                case .whoop5:
                    // Write fixed CLIENT_HELLO to fd4b0002 to start session.
                    self.enqueueWrite(DeviceFamily.whoop5ClientHello, withResponse: true, label: "WHOOP 5 CLIENT_HELLO")
                }
            }
        }
    }

    nonisolated public func peripheral(
        _ peripheral: CBPeripheral,
        didWriteValueFor characteristic: CBCharacteristic,
        error: Error?
    ) {
        let errText = error?.localizedDescription
        Task { @MainActor in
            if let errText {
                self.emit(.log("Write error on \(characteristic.uuid.uuidString): \(errText)"))
                self.completeInFlightWrite()
                return
            }
            if characteristic.uuid == CBUUID(string: self.activeFamily.commandCharacteristicUUIDString) {
                if !self.connectHandshakeDone {
                    self.completeInFlightWrite()
                    self.runPostBondHandshake()
                } else {
                    self.completeInFlightWrite()
                }
            }
        }
    }

    nonisolated public func peripheral(
        _ peripheral: CBPeripheral,
        didUpdateValueFor characteristic: CBCharacteristic,
        error: Error?
    ) {
        guard error == nil, let data = characteristic.value else { return }
        let bytes = [UInt8](data)
        let uuid = characteristic.uuid

        Task { @MainActor in
            if uuid == Self.heartRateMeasurementUUID {
                if let parsed = StandardHeartRate.parse(bytes) {
                    // WHOOP 5 firmware emits raw ms on 0x2A37 instead of 1/1024s ticks.
                    let rrMs = (self.activeFamily == .whoop5) ? parsed.rrRawTicks : parsed.rr
                    self.latestHeartRate = parsed.hr
                    self.emit(.standardHeartRate(bpm: parsed.hr, rrMs: rrMs, contact: parsed.contact, timestamp: Date()))
                }
                return
            }

            if uuid == Self.batteryLevelUUID, let pct = bytes.first {
                self.latestBatteryPercent = Int(pct)
                self.emit(.battery(percent: Int(pct), millivolts: nil, charging: nil, timestamp: Date()))
                return
            }

            if uuid == Self.disModelNumberUUID || uuid == Self.disSerialNumberUUID || uuid == Self.disHardwareRevisionUUID {
                let text = String(bytes: bytes, encoding: .utf8)?.trimmingCharacters(in: .controlCharacters)
                if uuid == Self.disModelNumberUUID { self.disModel = text }
                if uuid == Self.disSerialNumberUUID { self.disSerial = text }
                if uuid == Self.disHardwareRevisionUUID { self.disHardwareRev = text }
                self.emit(.deviceInfo(model: self.disModel, serial: self.disSerial, hardwareRevision: self.disHardwareRev))
                return
            }

            // Custom WHOOP service fragmented notification -> Reassembler -> parseFrame
            let completeFrames = self.reassembler.feed(bytes)
            for frame in completeFrames {
                self.handleCompleteFrame(frame)
            }
        }
    }
}
