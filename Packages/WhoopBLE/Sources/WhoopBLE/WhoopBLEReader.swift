import Foundation
import CoreBluetooth
import Combine
import WhoopProtocol

/// One decoded reading emitted by `WhoopBLEReader` — pure data, no persistence or UI.
public enum WhoopReading: @unchecked Sendable {
    /// Standard BLE Heart Rate Measurement (`0x2A37`).
    /// On WHOOP 5/MG, `rrMs` already accounts for the firmware millisecond quirk (`rrRawTicks`).
    case standardHeartRate(bpm: Int, rrMs: [Int], contact: StandardHRContact, timestamp: Date)
    /// Standard BLE Battery Level (`0x2A19`) or custom battery reply.
    case battery(percent: Int, millivolts: Int?, charging: Bool?, timestamp: Date)
    /// Instant charging / battery-pack attach-detach state transition (`CHARGING_ON`, `CHARGING_OFF`, `BATTERY_PACK_CONNECTED`, `BATTERY_PACK_REMOVED`, or 5/MG `packInfoEvent 109`).
    case chargingState(isCharging: Bool, packPercent: Int?, timestamp: Date)
    /// Decoded live WHOOP custom-service frame (`parseFrame` + `extractStreams`).
    case liveFrame(frame: ParsedFrame, streams: Streams)
    /// Live 100 Hz 6-axis raw IMU batch (accelerometer in g + gyroscope in deg/s + optional HR/RR)
    /// decoded from WHOOP 4.0 (`1917`) or WHOOP 5.0/MG (`1244`) during active Strength VBT sessions.
    case rawImu(batch: WhoopImuBatch, timestamp: Date)
    /// One historical offload chunk collected between `HISTORY_START` and `HISTORY_END`.
    /// Call `ackHistoricalChunk(endData:)` after consuming/saving this chunk so the strap
    /// advances its trim pointer safely.
    case historicalChunk(unix: UInt32, trimCursor: UInt32, endData: [UInt8], streams: Streams)
    /// Strap signalled `HISTORY_COMPLETE`.
    case historicalComplete
    /// Historical offload stalled mid-stream (e.g. strap walked out of BLE range for 18s).
    /// Consumers should reconcile any already-saved chunks in provisional mode and schedule a soft retry.
    case historicalStalled
    /// Raw Device Information Service value (`0x2A24` model, `0x2A25` serial, `0x2A27` hwRev).
    case deviceInfo(model: String?, serial: String?, hardwareRevision: String?)
    /// Diagnostic / lifecycle log message.
    case log(String)
}

/// Pure CoreBluetooth reader for WHOOP 4.0 (`6108…`) and WHOOP 5.0 / MG (`fd4b…`) straps.
///
/// Key architecture guarantees:
/// - **Dedicated background BLE queue** (`bleQueue`): all CoreBluetooth delegate callbacks, fragment
///   reassembly, CRC verification, frame decoding, and historical stream extraction run completely
///   off the main thread so the UI stays locked at 120 FPS even during heavy historical offloads.
/// - **True never-unpair persistence & iOS state restoration**: persists paired peripheral UUID, name,
///   and model family; attaches `peripheral.delegate` synchronously inside `willRestoreState`; uses
///   iOS 17+ `CBConnectPeripheralOptionEnableAutoReconnect` plus immediate pending `central.connect`
///   (zero sleep timers, zero 5-attempt give-up cap) so `bluetoothd` keeps the strap connected across
///   screen lock, sleep, background suspension, and phone reboots.
/// - **Dual-family auto-detection & continuous `BackfillPolicy` sync**: discovers both 4.0 and 5.0/MG
///   services automatically, pauses noisy 1 Hz custom frames while in background (saving battery &
///   preventing iOS jetsam while the strap banks 100% of samples on flash), and drains history on
///   connect, foreground resume, strap `EVENT` prompts, and 15-minute periodic intervals.
@MainActor
public final class WhoopBLEReader: NSObject, ObservableObject {

    /// App-wide singleton initialized early in `UIApplicationDelegate` so iOS CoreBluetooth background
    /// state restoration (`CBCentralManagerOptionRestoreIdentifierKey`) never misses a wake event.
    public static let shared = WhoopBLEReader(startCentralManager: true)

    public enum ConnectionState: String, Equatable, Sendable {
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

    // Published live state (mutations deduplicated before hopping to @MainActor)
    @Published public private(set) var connectionState: ConnectionState = .idle
    @Published public private(set) var bluetoothState: CBManagerState = .unknown
    @Published public private(set) var connectedModel: WhoopModel?
    @Published public private(set) var strapName: String?
    @Published public private(set) var latestHeartRate: Int?
    @Published public private(set) var latestBatteryPercent: Int?
    @Published public private(set) var isCharging: Bool = false
    @Published public private(set) var batteryPackPercent: Int? = nil
    @Published public private(set) var isOffloadingHistory: Bool = false
    @Published public private(set) var isLiveImuStreaming: Bool = false
    @Published public private(set) var firmwareVersion: String?
    @Published public private(set) var strapClockDriftSeconds: Int?
    @Published public private(set) var backlogPagesBehind: Int?
    @Published public private(set) var autoReconnectEnabled: Bool = true
    @Published public private(set) var lastKnownStrapUUID: String?

    /// Stream of all decoded readings from the strap.
    public let readings: AsyncStream<WhoopReading>
    private let continuation: AsyncStream<WhoopReading>.Continuation
    private let core: BleCore

    private static let lastStrapUUIDKey  = "improving_last_whoop_peripheral_uuid_v1"
    private static let lastStrapNameKey  = "improving_last_whoop_peripheral_name_v1"
    private static let autoReconnectKey  = "improving_whoop_auto_reconnect_v1"
    private static let restoreIdentifier = "com.improving.whoop.ble.central.v1"

    /// Pure, deterministic classifier translating WHOOP BLE `EventNumber` names (`CHARGING_ON`, `CHARGING_OFF`,
    /// `BATTERY_PACK_CONNECTED`, `BATTERY_PACK_REMOVED`) and `BATTERY_LEVEL` charging bits into a charging Bool.
    public nonisolated static func interpretChargingTransition(eventKind: String, batteryCharging: Bool? = nil) -> Bool? {
        if eventKind.hasPrefix("CHARGING_ON") || eventKind.hasPrefix("BATTERY_PACK_CONNECTED") {
            return true
        }
        if eventKind.hasPrefix("CHARGING_OFF") || eventKind.hasPrefix("BATTERY_PACK_REMOVED") {
            return false
        }
        return batteryCharging
    }

    /// Number of serialized BLE writes currently queued behind the in-flight command.
    public var pendingQueuedCommandCount: Int { core.pendingQueuedCommandCountSnapshot }

    public convenience override init() {
        self.init(startCentralManager: true)
    }

    public init(startCentralManager: Bool) {
        var cont: AsyncStream<WhoopReading>.Continuation!
        self.readings = AsyncStream<WhoopReading>(bufferingPolicy: .bufferingNewest(256)) { cont = $0 }
        self.continuation = cont

        let savedUUID = UserDefaults.standard.string(forKey: Self.lastStrapUUIDKey)
        let savedName = UserDefaults.standard.string(forKey: Self.lastStrapNameKey)
        let savedAuto: Bool = UserDefaults.standard.object(forKey: Self.autoReconnectKey) as? Bool ?? true
        let savedModel = WhoopModel.persisted

        self.lastKnownStrapUUID = savedUUID
        self.strapName = savedName
        self.connectedModel = savedUUID != nil ? savedModel : nil
        self.autoReconnectEnabled = savedAuto

        let bleCore = BleCore(
            continuation: cont,
            initialModel: savedModel,
            initialUUID: savedUUID,
            initialStrapName: savedName,
            initialAutoReconnect: savedAuto
        )
        self.core = bleCore
        super.init()

        bleCore.onStateDiff = { [weak self] diff in
            Task { @MainActor [weak self] in
                self?.applyStateDiff(diff)
            }
        }
        if startCentralManager {
            bleCore.startCentralManager()
        }
    }

    deinit {
        core.shutdown()
        continuation.finish()
    }

    // MARK: - Public Controls (Dispatched Non-Blocking to Dedicated BLE Queue)

    /// Start scanning for a WHOOP strap (scans both 4.0 and 5.0/MG custom services if `model` is nil).
    /// Checks already-known/bonded peripherals first for instant reconnect before scanning the air.
    public func startScanning(for model: WhoopModel? = nil) {
        autoReconnectEnabled = true
        core.startScanning(for: model)
    }

    /// Reconnects silently to the last paired WHOOP strap (if known) when Bluetooth is powered on.
    /// Returns `true` if a saved strap exists and reconnect/restore is armed or already active.
    @discardableResult
    public func reconnectLastStrapIfKnown(model: WhoopModel? = nil) -> Bool {
        guard autoReconnectEnabled, lastKnownStrapUUID != nil else { return false }
        core.reconnectLastStrapIfKnown(model: model, allowFallbackScan: true)
        return true
    }

    /// Notify the BLE stack when the app transitions between foreground and background.
    /// In background we pause the 1 Hz live HR custom flood (saving battery and avoiding iOS CPU kills)
    /// while keeping the BLE link connected and draining banked strap flash history seamlessly.
    public func setAppInBackground(_ inBackground: Bool) {
        core.setAppInBackground(inBackground)
    }

    /// Request a rate-limited (`BackfillPolicy`) historical catch-up if connected and not already offloading.
    public func triggerBackfillIfAllowed(manual: Bool = false) {
        core.triggerBackfill(manual: manual)
    }

    public func stopScanning() {
        core.stopScanning()
    }

    public func disconnect() {
        autoReconnectEnabled = false
        core.disconnect(forgetUUID: false)
    }

    /// Forget the cached peripheral UUID so the next scan pairs fresh.
    public func forgetPairedStrap() {
        autoReconnectEnabled = false
        lastKnownStrapUUID = nil
        strapName = nil
        connectedModel = nil
        core.disconnect(forgetUUID: true)
    }

    /// Send a safe, curated `WhoopCommand` framed for the connected strap family (4.0 CRC8 vs 5/MG puffin CRC16).
    /// All writes are strictly serialized (1 in-flight write at a time) so WHOOP 4.0 never drops back-to-back GATT commands.
    public func sendCommand(_ command: WhoopCommand, payload: [UInt8] = [0x00], withResponse: Bool = true) {
        core.sendCommand(command, payload: payload, withResponse: withResponse)
    }

    /// Toggle realtime custom-service HR streaming on the strap.
    public func setRealtimeHR(enabled: Bool) {
        core.setRealtimeHR(enabled: enabled)
    }

    /// Start live 100 Hz 6-axis raw IMU streaming (WHOOP 4.0 `1917` & WHOOP 5.0/MG `1244`)
    /// for real-time Strength VBT phase/velocity/depth tracking.
    public func startLiveImuStream() {
        core.setLiveImuStream(enabled: true)
    }

    /// Stop live 100 Hz raw IMU streaming and restore normal low-power heart rate telemetry.
    public func stopLiveImuStream() {
        core.setLiveImuStream(enabled: false)
    }

    /// Ask the strap for its stored historical record range (`GET_DATA_RANGE`).
    public func requestDataRange() {
        core.sendCommand(.getDataRange, payload: [0x00], withResponse: true)
    }

    /// Start draining banked historical biometric data from the strap (`SEND_HISTORICAL_DATA`).
    public func requestHistoricalData() {
        core.requestHistoricalData(manual: true)
    }

    /// Acknowledge a historical chunk (`HISTORICAL_DATA_RESULT`) ONLY AFTER you have durably saved it.
    /// This advances the strap's trim cursor so the strap may free those banked records.
    public func ackHistoricalChunk(endData: [UInt8]) {
        core.ackHistoricalChunk(endData: endData)
    }

    /// Ask the strap to abort an in-progress historical offload without trimming unacked chunks.
    public func abortHistoricalData() {
        core.abortHistoricalData()
    }

    /// Trigger a short, reversible haptic vibration test on the connected strap.
    public func sendHapticTest() {
        core.sendHapticTest()
    }

    /// Enable or disable standard BLE 0x180D Heart Rate broadcast so the WHOOP strap can also stream HR
    /// to cycling computers, treadmills, or other BLE receivers.
    public func setBroadcastHR(enabled: Bool) {
        core.setBroadcastHR(enabled: enabled)
    }

    /// Arm the strap's native firmware haptic wake alarm using the hardware-confirmed payload for the active family.
    /// Returns false if not connected or if the target date is in the past.
    @discardableResult
    public func armStrapAlarm(wakeDate: Date) -> Bool {
        guard connectionState == .ready else { return false }
        let nowSec = Date().timeIntervalSince1970
        let targetSec = wakeDate.timeIntervalSince1970
        guard targetSec > nowSec + 30 else { return false }
        core.armStrapAlarm(wakeDate: wakeDate)
        return true
    }

    /// Cancel any armed firmware haptic alarm on the connected strap.
    public func disableStrapAlarm() {
        guard connectionState == .ready else { return }
        core.disableStrapAlarm()
    }

    // MARK: - MainActor State Diff Application (Zero Redundant @Published Fires!)

    private func applyStateDiff(_ diff: BleStateDiff) {
        if let v = diff.connectionState, v != connectionState { connectionState = v }
        if let v = diff.bluetoothState, v != bluetoothState { bluetoothState = v }
        if diff.updateConnectedModel, diff.connectedModel != connectedModel { connectedModel = diff.connectedModel }
        if diff.updateStrapName, diff.strapName != strapName { strapName = diff.strapName }
        if diff.updateLatestHeartRate, diff.latestHeartRate != latestHeartRate { latestHeartRate = diff.latestHeartRate }
        if diff.updateLatestBatteryPercent, diff.latestBatteryPercent != latestBatteryPercent { latestBatteryPercent = diff.latestBatteryPercent }
        if let v = diff.isCharging, v != isCharging { isCharging = v }
        if diff.updateBatteryPackPercent, diff.batteryPackPercent != batteryPackPercent { batteryPackPercent = diff.batteryPackPercent }
        if let v = diff.isOffloadingHistory, v != isOffloadingHistory { isOffloadingHistory = v }
        if let v = diff.isLiveImuStreaming, v != isLiveImuStreaming { isLiveImuStreaming = v }
        if diff.updateFirmwareVersion, diff.firmwareVersion != firmwareVersion { firmwareVersion = diff.firmwareVersion }
        if diff.updateStrapClockDriftSeconds, diff.strapClockDriftSeconds != strapClockDriftSeconds { strapClockDriftSeconds = diff.strapClockDriftSeconds }
        if diff.updateBacklogPagesBehind, diff.backlogPagesBehind != backlogPagesBehind { backlogPagesBehind = diff.backlogPagesBehind }
        if let v = diff.autoReconnectEnabled, v != autoReconnectEnabled { autoReconnectEnabled = v }
        if diff.updateLastKnownStrapUUID, diff.lastKnownStrapUUID != lastKnownStrapUUID { lastKnownStrapUUID = diff.lastKnownStrapUUID }
    }
}

// MARK: - Compact UI State Diff Packet

private struct BleStateDiff: Sendable {
    var connectionState: WhoopBLEReader.ConnectionState? = nil
    var bluetoothState: CBManagerState? = nil
    var updateConnectedModel: Bool = false
    var connectedModel: WhoopModel? = nil
    var updateStrapName: Bool = false
    var strapName: String? = nil
    var updateLatestHeartRate: Bool = false
    var latestHeartRate: Int? = nil
    var updateLatestBatteryPercent: Bool = false
    var latestBatteryPercent: Int? = nil
    var isCharging: Bool? = nil
    var updateBatteryPackPercent: Bool = false
    var batteryPackPercent: Int? = nil
    var isOffloadingHistory: Bool? = nil
    var isLiveImuStreaming: Bool? = nil
    var updateFirmwareVersion: Bool = false
    var firmwareVersion: String? = nil
    var updateStrapClockDriftSeconds: Bool = false
    var strapClockDriftSeconds: Int? = nil
    var updateBacklogPagesBehind: Bool = false
    var backlogPagesBehind: Int? = nil
    var autoReconnectEnabled: Bool? = nil
    var updateLastKnownStrapUUID: Bool = false
    var lastKnownStrapUUID: String? = nil
}

// MARK: - Dedicated Background-Queue CoreBluetooth Engine (100% Off-Main-Thread!)

private final class BleCore: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate, @unchecked Sendable {

    private struct QueuedWrite {
        let bytes: [UInt8]
        let withResponse: Bool
        let label: String
    }

    private let bleQueue = DispatchQueue(label: "com.improving.whoop.ble.queue", qos: .userInitiated)
    private let continuation: AsyncStream<WhoopReading>.Continuation
    var onStateDiff: ((BleStateDiff) -> Void)?

    private static let lastStrapUUIDKey  = "improving_last_whoop_peripheral_uuid_v1"
    private static let lastStrapNameKey  = "improving_last_whoop_peripheral_name_v1"
    private static let autoReconnectKey  = "improving_whoop_auto_reconnect_v1"
    private static let selectedModelKey  = "selectedWhoopModel"
    private static let restoreIdentifier = "com.improving.whoop.ble.central.v1"

    private static let allWhoopScanServices: [CBUUID] = [
        WhoopModel.whoop4.scanService,
        WhoopModel.whoop5mg.scanService,
    ]

    private static let allDiscoverServices: [CBUUID] = [
        WhoopModel.whoop4.scanService,
        WhoopModel.whoop5mg.scanService,
        WhoopBLEReader.heartRateServiceUUID,
        WhoopBLEReader.batteryServiceUUID,
        WhoopBLEReader.deviceInfoServiceUUID,
    ]

    private static func persistentConnectOptions() -> [String: Any] {
        var opts: [String: Any] = [
            CBConnectPeripheralOptionNotifyOnConnectionKey: false,
            CBConnectPeripheralOptionNotifyOnDisconnectionKey: false,
        ]
        #if os(iOS)
        if #available(iOS 17.0, *) {
            opts[CBConnectPeripheralOptionEnableAutoReconnect] = true
        }
        #endif
        return opts
    }

    // All mutable fields below are strictly accessed on `bleQueue`
    private var central: CBCentralManager?
    private var peripheral: CBPeripheral?
    private var commandCharacteristic: CBCharacteristic?
    private var connectionState: WhoopBLEReader.ConnectionState = .idle
    private var targetModel: WhoopModel
    private var activeFamily: DeviceFamily
    private var connectedModel: WhoopModel?
    private var strapName: String?
    private var lastKnownStrapUUID: String?
    private var autoReconnectEnabled: Bool
    private var userRequestedDisconnect: Bool = false
    private var isManualFreshScan: Bool = false
    private var pendingManualScan: Bool = false
    private var isAppInBackground: Bool = false

    // Background state restoration slots (populated synchronously inside willRestoreState, executed once .poweredOn!)
    private var pendingRestoredConnectedPeripheral: CBPeripheral?
    private var pendingRestoredConnectPeripheral: CBPeripheral?

    // Per-link protocol state
    private var reassembler: Reassembler
    private var commandSeq: UInt8 = 1
    private var bondProbeSent: Bool = false
    private var bondRetryCount: Int = 0
    private var connectHandshakeDone: Bool = false
    private var gotClockReplyThisLink: Bool = false
    private var gotDataRangeReplyThisLink: Bool = false
    private var autoOffloadDispatchedThisLink: Bool = false
    private var isOffloadingHistory: Bool = false
    private var liveImuStreamingEnabled: Bool = false
    private var pendingHistoryFrames: [ParsedFrame] = []
    private var commandQueue: [QueuedWrite] = []
    private var isWriteInFlight: Bool = false
    private var failToConnectAttempts: Int = 0

    // Timers & watchdogs on `bleQueue`
    private var writeWatchdogWorkItem: DispatchWorkItem?
    private var pendingAutoOffloadWorkItem: DispatchWorkItem?
    private var offloadStallWatchdogWorkItem: DispatchWorkItem?
    private var handshakeRetryWorkItem: DispatchWorkItem?
    private var failReconnectWorkItem: DispatchWorkItem?
    private var periodicBackfillTimer: DispatchSourceTimer?

    // Strap metadata & backfill pacing
    private var disModel: String?
    private var disSerial: String?
    private var disHardwareRev: String?
    private var sessionDeviceClockRef: Int?
    private var sessionWallClockRef: Int?
    private var sessionOldestUnix: Int?
    private var sessionNewestUnix: Int?
    private var strapClockDriftSeconds: Int?
    private var lastBackfillAt: TimeInterval?
    private var emptySyncStreak: Int = 0
    private var currentOffloadReceivedRecords: Bool = false
    private var lastPublishedHrBpm: Int?
    private var lastPublishedHrAt: TimeInterval = 0

    private let countLock = NSLock()
    private var _queuedCommandCount: Int = 0

    var pendingQueuedCommandCountSnapshot: Int {
        countLock.lock()
        defer { countLock.unlock() }
        return _queuedCommandCount
    }

    init(
        continuation: AsyncStream<WhoopReading>.Continuation,
        initialModel: WhoopModel,
        initialUUID: String?,
        initialStrapName: String?,
        initialAutoReconnect: Bool
    ) {
        self.continuation = continuation
        self.targetModel = initialModel
        self.activeFamily = initialModel.deviceFamily
        self.connectedModel = initialUUID != nil ? initialModel : nil
        self.lastKnownStrapUUID = initialUUID
        self.strapName = initialStrapName
        self.autoReconnectEnabled = initialAutoReconnect
        self.reassembler = Reassembler(family: initialModel.deviceFamily)
        super.init()
    }

    func startCentralManager() {
        // Use synchronous dispatch on bleQueue so CBCentralManager(restoreIdentifier:) is registered
        // BEFORE UIApplicationDelegate.didFinishLaunchingWithOptions returns during iOS background BLE wakes!
        bleQueue.sync {
            guard self.central == nil else { return }
            #if os(iOS)
            let opts: [String: Any] = [
                CBCentralManagerOptionRestoreIdentifierKey: Self.restoreIdentifier,
                CBCentralManagerOptionShowPowerAlertKey: false,
            ]
            self.central = CBCentralManager(delegate: self, queue: self.bleQueue, options: opts)
            #else
            self.central = CBCentralManager(delegate: self, queue: self.bleQueue)
            #endif
        }
    }

    func shutdown() {
        bleQueue.async { [weak self] in
            guard let self else { return }
            self.cancelAllTimers()
            self.central?.stopScan()
            self.central?.delegate = nil
            self.peripheral?.delegate = nil
        }
    }

    // MARK: - Queue-Dispatched Public Commands

    func startScanning(for model: WhoopModel?) {
        bleQueue.async { [weak self] in
            guard let self else { return }
            if let model {
                self.targetModel = model
                UserDefaults.standard.set(model.rawValue, forKey: Self.selectedModelKey)
            }
            self.userRequestedDisconnect = false
            self.autoReconnectEnabled = true
            self.isManualFreshScan = true
            self.failToConnectAttempts = 0
            UserDefaults.standard.set(true, forKey: Self.autoReconnectKey)
            self.failReconnectWorkItem?.cancel()

            guard let central = self.central, central.state == .poweredOn else {
                self.pendingManualScan = true
                self.setConnectionState(.connecting)
                self.emit(.log("Esperando encendido de Bluetooth para conectar WHOOP…"))
                return
            }

            if self.attemptPersistentReconnect(for: model ?? self.targetModel, allowFallbackScan: false) {
                return
            }

            self.beginServiceFilteredScan(services: model.map { [$0.scanService, $0.fallbackScanModel.scanService] } ?? Self.allWhoopScanServices)
        }
    }

    func reconnectLastStrapIfKnown(model: WhoopModel?, allowFallbackScan: Bool) {
        bleQueue.async { [weak self] in
            guard let self else { return }
            if let model { self.targetModel = model }
            guard self.autoReconnectEnabled, !self.userRequestedDisconnect else { return }
            guard let central = self.central, central.state == .poweredOn else { return }
            guard self.connectionState == .idle || self.connectionState == .disconnected else { return }
            self.isManualFreshScan = false
            _ = self.attemptPersistentReconnect(for: model ?? self.targetModel, allowFallbackScan: allowFallbackScan)
        }
    }

    func setAppInBackground(_ inBackground: Bool) {
        bleQueue.async { [weak self] in
            guard let self else { return }
            let changed = (self.isAppInBackground != inBackground)
            self.isAppInBackground = inBackground
            guard changed else { return }

            if inBackground {
                // Pause noisy 1 Hz custom realtime HR notifications in background so iOS doesn't wake CPU
                // 3,600x/hour and kill the process; the strap keeps banking 100% of samples in onboard flash
                // and delivers them via EVENT prompts + periodic historical offload!
                if self.connectionState == .ready, self.commandCharacteristic != nil, !self.isOffloadingHistory {
                    self.sendCommandOnQueue(.toggleRealtimeHR, payload: [0x00], withResponse: false)
                }
            } else {
                // Returning to foreground: re-enable live HR immediately and catch up any background minutes!
                if self.connectionState == .ready, self.commandCharacteristic != nil {
                    self.sendCommandOnQueue(.toggleRealtimeHR, payload: [0x01], withResponse: true)
                    self.triggerBackfillOnQueue(trigger: .foreground)
                } else if self.autoReconnectEnabled, !self.userRequestedDisconnect, self.lastKnownStrapUUID != nil {
                    if let central = self.central, central.state == .poweredOn,
                       self.connectionState == .idle || self.connectionState == .disconnected {
                        _ = self.attemptPersistentReconnect(for: self.targetModel, allowFallbackScan: true)
                    }
                }
            }
        }
    }

    func triggerBackfill(manual: Bool) {
        bleQueue.async { [weak self] in
            guard let self else { return }
            self.triggerBackfillOnQueue(trigger: manual ? .manual : .foreground)
        }
    }

    func stopScanning() {
        bleQueue.async { [weak self] in
            guard let self else { return }
            self.pendingManualScan = false
            self.central?.stopScan()
            if self.connectionState == .scanning {
                self.setConnectionState(.idle)
            }
        }
    }

    func disconnect(forgetUUID: Bool) {
        bleQueue.async { [weak self] in
            guard let self else { return }
            self.userRequestedDisconnect = true
            self.autoReconnectEnabled = false
            self.pendingManualScan = false
            self.pendingRestoredConnectedPeripheral = nil
            self.pendingRestoredConnectPeripheral = nil
            UserDefaults.standard.set(false, forKey: Self.autoReconnectKey)

            if forgetUUID {
                UserDefaults.standard.removeObject(forKey: Self.lastStrapUUIDKey)
                UserDefaults.standard.removeObject(forKey: Self.lastStrapNameKey)
                self.lastKnownStrapUUID = nil
                self.strapName = nil
                self.connectedModel = nil
            }

            self.central?.stopScan()
            if let p = self.peripheral {
                self.central?.cancelPeripheralConnection(p)
            }
            self.resetTransientLinkState(clearPeripheral: true)
            self.setConnectionState(.disconnected)

            var diff = BleStateDiff()
            diff.autoReconnectEnabled = false
            if forgetUUID {
                diff.updateLastKnownStrapUUID = true
                diff.lastKnownStrapUUID = nil
                diff.updateStrapName = true
                diff.strapName = nil
                diff.updateConnectedModel = true
                diff.connectedModel = nil
            }
            self.pushDiff(diff)
        }
    }

    func sendCommand(_ command: WhoopCommand, payload: [UInt8], withResponse: Bool) {
        bleQueue.async { [weak self] in
            self?.sendCommandOnQueue(command, payload: payload, withResponse: withResponse)
        }
    }

    func setRealtimeHR(enabled: Bool) {
        bleQueue.async { [weak self] in
            self?.sendCommandOnQueue(.toggleRealtimeHR, payload: [enabled ? 0x01 : 0x00], withResponse: true)
        }
    }

    func setLiveImuStream(enabled: Bool) {
        bleQueue.async { [weak self] in
            guard let self else { return }
            guard self.peripheral != nil, self.commandCharacteristic != nil else {
                self.liveImuStreamingEnabled = false
                var diff = BleStateDiff()
                diff.isLiveImuStreaming = false
                self.pushDiff(diff)
                return
            }
            if enabled {
                if self.isOffloadingHistory {
                    self.isOffloadingHistory = false
                    self.pendingHistoryFrames.removeAll()
                    self.offloadStallWatchdogWorkItem?.cancel()
                    self.sendCommandOnQueue(.abortHistoricalTransmits, payload: [0x00], withResponse: true)
                }
                self.liveImuStreamingEnabled = true
                var diff = BleStateDiff()
                diff.isOffloadingHistory = false
                diff.isLiveImuStreaming = true
                self.pushDiff(diff)
                switch self.activeFamily {
                case .whoop4:
                    self.sendCommandOnQueue(.startRawData, payload: [0x01], withResponse: true)
                    self.sendCommandOnQueue(.toggleIMUMode, payload: [0x01], withResponse: true)
                case .whoop5:
                    self.sendCommandOnQueue(.startRawData, payload: [0x01], withResponse: true)
                    self.sendCommandOnQueue(.toggleIMUMode, payload: [0x01, 0x01], withResponse: true)
                }
                self.emit(.log("IMU 100 Hz (6 ejes) activado en \(self.connectedModel?.displayName ?? "WHOOP")"))
            } else {
                let wasEnabled = self.liveImuStreamingEnabled
                self.liveImuStreamingEnabled = false
                var diff = BleStateDiff()
                diff.isLiveImuStreaming = false
                self.pushDiff(diff)
                guard wasEnabled else { return }
                switch self.activeFamily {
                case .whoop4:
                    self.sendCommandOnQueue(.toggleIMUMode, payload: [0x00], withResponse: true)
                    self.sendCommandOnQueue(.stopRawData, payload: [0x00], withResponse: true)
                case .whoop5:
                    self.sendCommandOnQueue(.toggleIMUMode, payload: [0x00, 0x00], withResponse: true)
                    self.sendCommandOnQueue(.stopRawData, payload: [0x00], withResponse: true)
                }
                if !self.isAppInBackground {
                    self.sendCommandOnQueue(.toggleRealtimeHR, payload: [0x01], withResponse: true)
                }
                self.emit(.log("IMU 100 Hz detenido en \(self.connectedModel?.displayName ?? "WHOOP")"))
                // Gently recover any 5-min historical bins paused during the live strength session
                self.bleQueue.asyncAfter(deadline: .now() + 2.5) { [weak self] in
                    guard let self, !self.liveImuStreamingEnabled else { return }
                    self.triggerBackfillOnQueue(trigger: .foreground)
                }
            }
        }
    }

    func requestHistoricalData(manual: Bool) {
        bleQueue.async { [weak self] in
            guard let self else { return }
            if manual {
                self.startHistoricalOffloadNow()
            } else {
                self.triggerBackfillOnQueue(trigger: .periodic)
            }
        }
    }

    func ackHistoricalChunk(endData: [UInt8]) {
        bleQueue.async { [weak self] in
            guard let self, endData.count >= 8 else { return }
            let payload: [UInt8] = [0x01] + Array(endData.prefix(8))
            self.sendCommandOnQueue(.historicalDataResult, payload: payload, withResponse: true)
        }
    }

    func abortHistoricalData() {
        bleQueue.async { [weak self] in
            guard let self else { return }
            self.isOffloadingHistory = false
            self.pendingHistoryFrames.removeAll()
            self.offloadStallWatchdogWorkItem?.cancel()
            var diff = BleStateDiff()
            diff.isOffloadingHistory = false
            self.pushDiff(diff)
            self.sendCommandOnQueue(.abortHistoricalTransmits, payload: [0x00], withResponse: true)
        }
    }

    func sendHapticTest() {
        bleQueue.async { [weak self] in
            guard let self else { return }
            guard self.peripheral != nil, self.commandCharacteristic != nil else {
                self.emit(.log("No se pudo vibrar: WHOOP no conectada"))
                return
            }
            switch self.activeFamily {
            case .whoop4:
                self.sendCommandOnQueue(.runHapticsPattern, payload: [0x02, 0x03, 0x00, 0x00, 0x00], withResponse: true)
                self.emit(.log("Vibración de prueba enviada a WHOOP 4.0"))
            case .whoop5:
                let bytes = puffinCommandFrame(
                    cmd: 19,
                    seq: self.nextSeq(),
                    payload: MaverickHaptics.notificationBuzz(loops: 2)
                )
                self.enqueueWrite(bytes, withResponse: true, label: "Maverick Haptic Buzz")
                self.emit(.log("Vibración de prueba enviada a WHOOP 5.0 / MG"))
            }
        }
    }

    func setBroadcastHR(enabled: Bool) {
        bleQueue.async { [weak self] in
            guard let self else { return }
            switch self.activeFamily {
            case .whoop4:
                self.sendCommandOnQueue(.toggleGenericHRProfile, payload: [enabled ? 0x01 : 0x00], withResponse: true)
                self.emit(.log("Emisión FC BLE estándar \(enabled ? "activada" : "desactivada") en WHOOP 4.0"))
            case .whoop5:
                let payload: [UInt8] = [0x01] + Whoop5Config.deviceConfigBody(
                    name: "whoop_live_hr_in_adv_ind_pkt",
                    value: enabled ? 0x31 : 0x30
                )
                self.sendCommandOnQueue(.setDeviceConfig, payload: payload, withResponse: true)
                self.emit(.log("Emisión FC BLE estándar \(enabled ? "activada" : "desactivada") en WHOOP 5.0 / MG"))
            }
        }
    }

    func armStrapAlarm(wakeDate: Date) {
        bleQueue.async { [weak self] in
            guard let self, self.connectionState == .ready, self.commandCharacteristic != nil else { return }
            let targetSec = wakeDate.timeIntervalSince1970
            switch self.activeFamily {
            case .whoop4:
                let epochU32 = UInt32(clamping: Int64(targetSec.rounded()))
                self.sendCommandOnQueue(.setAlarmTime, payload: WhoopCommand.setAlarmPayload(epochSec: epochU32), withResponse: true)
                if let drift = self.strapClockDriftSeconds, abs(drift) > 120 {
                    self.emit(.log("Alarma WHOOP 4.0 armada (aviso: desfase reloj \(drift)s)"))
                } else {
                    self.emit(.log("Alarma háptica armada en firmware WHOOP 4.0"))
                }
            case .whoop5:
                let wakeMs = Int64((targetSec * 1000.0).rounded())
                self.sendCommandOnQueue(.setAlarmTime, payload: AlarmPayload.setAlarmRev4(wakeEpochMs: wakeMs), withResponse: true)
                self.emit(.log("Alarma háptica armada en firmware WHOOP 5.0 / MG"))
            }
        }
    }

    func disableStrapAlarm() {
        bleQueue.async { [weak self] in
            guard let self, self.connectionState == .ready, self.commandCharacteristic != nil else { return }
            switch self.activeFamily {
            case .whoop4:
                self.sendCommandOnQueue(.disableAlarm, payload: [0x01], withResponse: true)
            case .whoop5:
                self.sendCommandOnQueue(.disableAlarm, payload: AlarmPayload.disableRev2(), withResponse: true)
            }
            self.emit(.log("Alarma háptica desactivada en WHOOP"))
        }
    }

    // MARK: - Internal Queue Helpers (Strictly on `bleQueue`)

    private func updateQueuedCountSnapshot() {
        countLock.lock()
        _queuedCommandCount = commandQueue.count
        countLock.unlock()
    }

    private func pushDiff(_ diff: BleStateDiff) {
        onStateDiff?(diff)
    }

    private func setConnectionState(_ next: WhoopBLEReader.ConnectionState) {
        guard connectionState != next else { return }
        connectionState = next
        var diff = BleStateDiff()
        diff.connectionState = next
        pushDiff(diff)
    }

    private func emit(_ reading: WhoopReading) {
        continuation.yield(reading)
    }

    private func sendCommandOnQueue(_ command: WhoopCommand, payload: [UInt8], withResponse: Bool) {
        guard peripheral != nil, commandCharacteristic != nil else {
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

    private func enqueueWrite(_ bytes: [UInt8], withResponse: Bool, label: String) {
        commandQueue.append(QueuedWrite(bytes: bytes, withResponse: withResponse, label: label))
        updateQueuedCountSnapshot()
        drainCommandQueue()
    }

    private func drainCommandQueue() {
        guard !isWriteInFlight, !commandQueue.isEmpty else { return }
        guard let peripheral, let cmdChar = commandCharacteristic else {
            commandQueue.removeAll()
            updateQueuedCountSnapshot()
            return
        }
        let next = commandQueue.removeFirst()
        updateQueuedCountSnapshot()
        let writeType: CBCharacteristicWriteType = next.withResponse ? .withResponse : .withoutResponse
        if next.withResponse {
            isWriteInFlight = true
            writeWatchdogWorkItem?.cancel()
            let item = DispatchWorkItem { [weak self] in
                guard let self, self.isWriteInFlight else { return }
                self.isWriteInFlight = false
                self.emit(.log("BLE write timeout (\(next.label)); avanzando cola"))
                self.drainCommandQueue()
            }
            writeWatchdogWorkItem = item
            bleQueue.asyncAfter(deadline: .now() + 3.0, execute: item)
        }
        peripheral.writeValue(Data(next.bytes), for: cmdChar, type: writeType)
        if !next.withResponse {
            drainCommandQueue()
        }
    }

    private func completeInFlightWrite() {
        writeWatchdogWorkItem?.cancel()
        writeWatchdogWorkItem = nil
        isWriteInFlight = false
        drainCommandQueue()
    }

    private func beginServiceFilteredScan(services: [CBUUID]) {
        guard let central, central.state == .poweredOn else { return }
        setConnectionState(.scanning)
        central.scanForPeripherals(withServices: services, options: [
            CBCentralManagerScanOptionAllowDuplicatesKey: false,
        ])
        emit(.log("Buscando WHOOP por Bluetooth…"))
    }

    @discardableResult
    private func attemptPersistentReconnect(for model: WhoopModel, allowFallbackScan: Bool) -> Bool {
        guard let central, central.state == .poweredOn else { return false }

        // 1. Check peripherals ALREADY connected at the OS level exposing either WHOOP service
        let connected = central.retrieveConnectedPeripherals(withServices: Self.allWhoopScanServices)
        if let preferredMatch = lastKnownStrapUUID.flatMap({ saved in connected.first { $0.identifier.uuidString == saved } }) ?? connected.first {
            connectPeripheral(preferredMatch, model: model, reason: "Reenganchando WHOOP conectada")
            return true
        }

        // 2. Check our persisted bonded peripheral UUID (works across lock screen, background & most reboots!)
        if let uuidStr = lastKnownStrapUUID, let uuid = UUID(uuidString: uuidStr) {
            let known = central.retrievePeripherals(withIdentifiers: [uuid])
            if let saved = known.first {
                connectPeripheral(saved, model: model, reason: "Reconectando con \(strapName ?? model.displayName)")
                return true
            }
        }

        // 3. Cold-reboot fallback: if iOS bluetoothd hasn't cached the peripheral handle yet after a full reboot,
        // arm a low-power dual-service scan so the instant the strap advertises once, we attach automatically!
        if allowFallbackScan && lastKnownStrapUUID != nil {
            beginServiceFilteredScan(services: Self.allWhoopScanServices)
            return true
        }
        return false
    }

    private func connectPeripheral(_ p: CBPeripheral, model: WhoopModel, reason: String) {
        guard let central, central.state == .poweredOn else {
            pendingRestoredConnectPeripheral = p
            setConnectionState(.connecting)
            return
        }
        connectedModel = model
        activeFamily = model.deviceFamily
        reassembler = Reassembler(family: activeFamily)
        if let name = p.name, !name.isEmpty {
            strapName = name
        }
        peripheral = p
        peripheral?.delegate = self
        setConnectionState(.connecting)
        central.stopScan()
        central.connect(p, options: Self.persistentConnectOptions())

        var diff = BleStateDiff()
        diff.updateConnectedModel = true
        diff.connectedModel = model
        if let n = strapName {
            diff.updateStrapName = true
            diff.strapName = n
        }
        pushDiff(diff)
        emit(.log("\(reason): \(strapName ?? model.displayName)"))
    }

    private func attachAlreadyConnectedPeripheral(_ p: CBPeripheral) {
        peripheral = p
        peripheral?.delegate = self
        if let name = p.name, !name.isEmpty {
            strapName = name
            UserDefaults.standard.set(name, forKey: Self.lastStrapNameKey)
        }
        let idStr = p.identifier.uuidString
        lastKnownStrapUUID = idStr
        UserDefaults.standard.set(idStr, forKey: Self.lastStrapUUIDKey)

        // If iOS state restoration already kept services & characteristics populated, reuse them immediately!
        if let services = p.services, !services.isEmpty {
            detectFamilyFromServices(services)
            let cmdUUID = CBUUID(string: activeFamily.commandCharacteristicUUIDString)
            var foundCmd: CBCharacteristic? = nil
            for svc in services {
                guard let chars = svc.characteristics, !chars.isEmpty else {
                    setConnectionState(.discovering)
                    p.discoverCharacteristics(nil, for: svc)
                    continue
                }
                for c in chars {
                    if c.uuid == cmdUUID {
                        foundCmd = c
                    } else if (c.properties.contains(.notify) || c.properties.contains(.indicate)) && !c.isNotifying {
                        p.setNotifyValue(true, for: c)
                    }
                }
            }
            if let cmd = foundCmd {
                commandCharacteristic = cmd
                bondProbeSent = false
                connectHandshakeDone = false
                sendInitialBondOrHello()
                return
            }
        }

        setConnectionState(.discovering)
        p.discoverServices(Self.allDiscoverServices)
    }

    private func detectFamilyFromServices(_ services: [CBService]) {
        let uuids = Set(services.map { $0.uuid.uuidString.lowercased() })
        let detected: WhoopModel?
        if uuids.contains(DeviceFamily.whoop5.serviceUUIDString) {
            detected = .whoop5mg
        } else if uuids.contains(DeviceFamily.whoop4.serviceUUIDString) {
            detected = .whoop4
        } else {
            detected = nil
        }
        if let detected {
            let changed = (detected != connectedModel || detected.deviceFamily != activeFamily)
            connectedModel = detected
            targetModel = detected
            activeFamily = detected.deviceFamily
            if changed {
                reassembler = Reassembler(family: activeFamily)
            }
            UserDefaults.standard.set(detected.rawValue, forKey: Self.selectedModelKey)
            var diff = BleStateDiff()
            diff.updateConnectedModel = true
            diff.connectedModel = detected
            pushDiff(diff)
        }
    }

    private func sendInitialBondOrHello() {
        guard commandCharacteristic != nil, !bondProbeSent, !connectHandshakeDone else { return }
        bondProbeSent = true
        switch activeFamily {
        case .whoop4:
            let bondProbe = WhoopCommand.getBatteryLevel.frame(seq: nextSeq(), payload: [0x00])
            enqueueWrite(bondProbe, withResponse: true, label: "WHOOP 4.0 Bond Probe")
        case .whoop5:
            enqueueWrite(DeviceFamily.whoop5ClientHello, withResponse: true, label: "WHOOP 5 CLIENT_HELLO")
        }
    }

    private func runPostBondHandshake() {
        guard !connectHandshakeDone else { return }
        connectHandshakeDone = true
        failToConnectAttempts = 0
        bondRetryCount = 0
        setConnectionState(.ready)
        startPeriodicBackfillTimer()

        let wantRealtime = !isAppInBackground
        switch activeFamily {
        case .whoop4:
            sendCommandOnQueue(.exitHighFreqSync, payload: [0x00], withResponse: true)
            sendCommandOnQueue(.getHelloHarvard, payload: [0x00], withResponse: true)
            sendCommandOnQueue(.reportVersionInfo, payload: [0x00], withResponse: true)
            sendCommandOnQueue(.getClock, payload: [0x00], withResponse: true)
            sendCommandOnQueue(.sendR10R11Realtime, payload: [0x00], withResponse: true)
            sendCommandOnQueue(.toggleRealtimeHR, payload: [wantRealtime ? 0x01 : 0x00], withResponse: true)
            sendCommandOnQueue(.getDataRange, payload: [0x00], withResponse: true)
        case .whoop5:
            sendCommandOnQueue(.getHello, payload: [0x01], withResponse: true)
            sendCommandOnQueue(.getBatteryLevel, payload: [0x00], withResponse: true)
            sendCommandOnQueue(.getClock, payload: [0x00], withResponse: true)
            sendCommandOnQueue(.toggleRealtimeHR, payload: [wantRealtime ? 0x01 : 0x00], withResponse: true)
            sendCommandOnQueue(.getDataRange, payload: [0x00], withResponse: true)
        }

        // Fallback safety timer: if firmware skips GET_CLOCK or GET_DATA_RANGE, still trigger offload after 2.4s!
        pendingAutoOffloadWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            guard self.connectHandshakeDone, !self.autoOffloadDispatchedThisLink, !self.isOffloadingHistory else { return }
            if let drift = self.strapClockDriftSeconds, abs(drift) > 86_400 {
                self.emit(.log("⚠ Reloj WHOOP desincronizado (\(drift)s): descarga inicial pospuesta"))
                return
            }
            self.autoOffloadDispatchedThisLink = true
            self.startHistoricalOffloadNow()
        }
        pendingAutoOffloadWorkItem = item
        bleQueue.asyncAfter(deadline: .now() + 2.4, execute: item)
    }

    private func triggerGatedHistoricalOffloadIfReady() {
        guard connectHandshakeDone, !autoOffloadDispatchedThisLink, !isOffloadingHistory else { return }
        guard gotClockReplyThisLink && gotDataRangeReplyThisLink else { return }
        autoOffloadDispatchedThisLink = true
        pendingAutoOffloadWorkItem?.cancel()
        pendingAutoOffloadWorkItem = nil
        startHistoricalOffloadNow()
    }

    private func triggerBackfillOnQueue(trigger: BackfillTrigger) {
        guard connectionState == .ready, connectHandshakeDone, commandCharacteristic != nil, !isOffloadingHistory, !liveImuStreamingEnabled else { return }
        let now = Date().timeIntervalSince1970
        let clockUntrusted = (strapClockDriftSeconds.map { abs($0) > 86_400 } ?? false)
        guard BackfillPolicy.shouldRun(
            trigger: trigger,
            now: now,
            lastBackfillAt: lastBackfillAt,
            emptyStreak: emptySyncStreak,
            clockUntrusted: clockUntrusted
        ) else {
            return
        }
        gotClockReplyThisLink = false
        gotDataRangeReplyThisLink = false
        autoOffloadDispatchedThisLink = false
        sendCommandOnQueue(.getClock, payload: [0x00], withResponse: true)
        sendCommandOnQueue(.getDataRange, payload: [0x00], withResponse: true)
        // Gate offload behind fresh GET_CLOCK + GET_DATA_RANGE replies (2.4s safety fallback if firmware omits one)
        pendingAutoOffloadWorkItem?.cancel()
        let fallbackItem = DispatchWorkItem { [weak self] in
            guard let self else { return }
            guard self.connectHandshakeDone, !self.autoOffloadDispatchedThisLink, !self.isOffloadingHistory else { return }
            if let drift = self.strapClockDriftSeconds, abs(drift) > 86_400 {
                self.emit(.log("⚠ Reloj WHOOP desincronizado (\(drift)s): descarga pospuesta hasta corregir reloj"))
                return
            }
            self.autoOffloadDispatchedThisLink = true
            self.startHistoricalOffloadNow()
        }
        pendingAutoOffloadWorkItem = fallbackItem
        bleQueue.asyncAfter(deadline: .now() + 2.4, execute: fallbackItem)
    }

    private func startHistoricalOffloadNow() {
        guard peripheral != nil, commandCharacteristic != nil else { return }
        pendingHistoryFrames.removeAll(keepingCapacity: true)
        currentOffloadReceivedRecords = false
        lastBackfillAt = Date().timeIntervalSince1970
        setOffloadingHistory(true)
        armOffloadStallWatchdog()
        sendCommandOnQueue(.sendHistoricalData, payload: [0x00], withResponse: true)
    }

    private func setOffloadingHistory(_ active: Bool) {
        guard isOffloadingHistory != active else { return }
        isOffloadingHistory = active
        var diff = BleStateDiff()
        diff.isOffloadingHistory = active
        pushDiff(diff)
    }

    private func armOffloadStallWatchdog() {
        offloadStallWatchdogWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.isOffloadingHistory else { return }
            self.pendingHistoryFrames.removeAll(keepingCapacity: true)
            self.setOffloadingHistory(false)
            self.emit(.log("Descarga histórica en pausa (sin respuesta de la pulsera tras 18s)"))
            self.emit(.historicalStalled)
        }
        offloadStallWatchdogWorkItem = item
        bleQueue.asyncAfter(deadline: .now() + 18.0, execute: item)
    }

    private func startPeriodicBackfillTimer() {
        periodicBackfillTimer?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: bleQueue)
        timer.schedule(deadline: .now() + 900.0, repeating: 900.0, leeway: .seconds(60))
        timer.setEventHandler { [weak self] in
            self?.triggerBackfillOnQueue(trigger: .periodic)
        }
        timer.resume()
        periodicBackfillTimer = timer
    }

    private func cancelAllTimers() {
        writeWatchdogWorkItem?.cancel()
        writeWatchdogWorkItem = nil
        pendingAutoOffloadWorkItem?.cancel()
        pendingAutoOffloadWorkItem = nil
        offloadStallWatchdogWorkItem?.cancel()
        offloadStallWatchdogWorkItem = nil
        handshakeRetryWorkItem?.cancel()
        handshakeRetryWorkItem = nil
        failReconnectWorkItem?.cancel()
        failReconnectWorkItem = nil
        periodicBackfillTimer?.cancel()
        periodicBackfillTimer = nil
    }

    private func resetTransientLinkState(clearPeripheral: Bool) {
        cancelAllTimers()
        commandQueue.removeAll()
        updateQueuedCountSnapshot()
        isWriteInFlight = false
        if clearPeripheral {
            peripheral?.delegate = nil
            peripheral = nil
        }
        commandCharacteristic = nil
        bondProbeSent = false
        bondRetryCount = 0
        connectHandshakeDone = false
        gotClockReplyThisLink = false
        gotDataRangeReplyThisLink = false
        autoOffloadDispatchedThisLink = false
        liveImuStreamingEnabled = false
        var imuDiff = BleStateDiff()
        imuDiff.isLiveImuStreaming = false
        pushDiff(imuDiff)
        pendingHistoryFrames.removeAll()
        disModel = nil
        disSerial = nil
        disHardwareRev = nil
        sessionDeviceClockRef = nil
        sessionWallClockRef = nil
        sessionOldestUnix = nil
        sessionNewestUnix = nil
        strapClockDriftSeconds = nil

        var diff = BleStateDiff()
        if isOffloadingHistory {
            isOffloadingHistory = false
            diff.isOffloadingHistory = false
        }
        diff.updateBacklogPagesBehind = true
        diff.backlogPagesBehind = nil
        diff.updateStrapClockDriftSeconds = true
        diff.strapClockDriftSeconds = nil
        diff.isCharging = false
        diff.updateBatteryPackPercent = true
        diff.batteryPackPercent = nil
        pushDiff(diff)
    }

    private func nextSeq() -> UInt8 {
        let s = commandSeq
        commandSeq = commandSeq &+ 1
        if commandSeq == 0 { commandSeq = 1 }
        return s
    }

    private func handleCompleteFrame(_ raw: [UInt8]) {
        let parsed = parseFrame(raw, family: activeFamily)
        guard parsed.ok else { return }

        if liveImuStreamingEnabled, let imuBatch = WhoopRawImuDecoder.decode(rawFrame: raw, family: activeFamily) {
            if let hr = imuBatch.hrBpm {
                publishThrottledHr(hr)
            }
            emit(.rawImu(batch: imuBatch, timestamp: Date()))
            return
        }

        let nowUnix = Int(Date().timeIntervalSince1970)

        // Capture strap RTC clock, firmware version, and GET_DATA_RANGE window before historical offload begins
        if parsed.typeName == "COMMAND_RESPONSE" {
            var diff = BleStateDiff()
            var hasDiff = false
            if let strapClock = parsed.parsed["clock"]?.intValue, strapClock > 0 {
                sessionDeviceClockRef = strapClock
                sessionWallClockRef = nowUnix
                let drift = nowUnix - strapClock
                strapClockDriftSeconds = drift
                diff.updateStrapClockDriftSeconds = true
                diff.strapClockDriftSeconds = drift
                hasDiff = true
                gotClockReplyThisLink = true
                triggerGatedHistoricalOffloadIfReady()
            }
            if let fw = parsed.parsed["fw_harvard"]?.stringValue ?? parsed.parsed["fw_version"]?.stringValue {
                diff.updateFirmwareVersion = true
                diff.firmwareVersion = fw
                hasDiff = true
            }
            let cmdOff = (activeFamily == .whoop5) ? 10 : 6
            if DataRange.acceptsReply(raw, cmdOff: cmdOff, opcode: WhoopCommand.getDataRange.rawValue, verdictOK: parsed.ok),
               !DataRange.isPendingResponse(raw, cmdOff: cmdOff) {
                sessionOldestUnix = DataRange.oldestUnix(from: raw)
                sessionNewestUnix = DataRange.newestUnix(from: raw, wallNowUnix: nowUnix, futureSkewSeconds: 86_400)
                if let behind = DataRange.pagesBehind(from: raw, cmdOff: cmdOff) {
                    diff.updateBacklogPagesBehind = true
                    diff.backlogPagesBehind = behind
                    hasDiff = true
                }
                gotDataRangeReplyThisLink = true
                triggerGatedHistoricalOffloadIfReady()
            }
            if hasDiff { pushDiff(diff) }
        }

        // Strap-originated EVENT packet (e.g., HighFreqSyncPrompt, CHARGING_ON/OFF, BATTERY_PACK_CONNECTED/REMOVED, 5/MG packInfo 109)
        if parsed.typeName == "EVENT" {
            let evKind = parsed.parsed["event"]?.stringValue ?? ""
            if let transition = WhoopBLEReader.interpretChargingTransition(eventKind: evKind) {
                var diff = BleStateDiff()
                diff.isCharging = transition
                if !transition {
                    diff.updateBatteryPackPercent = true
                    diff.batteryPackPercent = nil
                }
                pushDiff(diff)
                emit(.chargingState(isCharging: transition, packPercent: nil, timestamp: Date()))
            } else if activeFamily == .whoop5,
                      (evKind.contains("(\(BatteryPackInfo.packInfoEvent))")
                        || (raw.count > 10 && Int(raw[10]) == BatteryPackInfo.packInfoEvent)),
                      let pack = BatteryPackInfo.decodeEventFrame(raw) {
                let packPct = pack.socPct.map { Int($0.rounded()) }
                var diff = BleStateDiff()
                diff.isCharging = pack.present
                diff.updateBatteryPackPercent = true
                diff.batteryPackPercent = pack.present ? packPct : nil
                pushDiff(diff)
                emit(.chargingState(isCharging: pack.present, packPercent: pack.present ? packPct : nil, timestamp: Date()))
            }
            triggerBackfillOnQueue(trigger: .strap)
        }

        // Historical metadata state machine (HISTORY_START / HISTORY_END / HISTORY_COMPLETE)
        if parsed.typeName == "METADATA" {
            switch classifyHistoricalMeta(parsed) {
            case .start:
                setOffloadingHistory(true)
                armOffloadStallWatchdog()
                pendingHistoryFrames.removeAll(keepingCapacity: true)
                return
            case .end(let unix, let trim):
                armOffloadStallWatchdog()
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
                if !streams.hr.isEmpty || !streams.rr.isEmpty || !streams.skinTemp.isEmpty {
                    currentOffloadReceivedRecords = true
                }
                let ackStart = (activeFamily == .whoop5) ? 21 : 17
                let endData = raw.count >= ackStart + 8 ? Array(raw[ackStart..<(ackStart + 8)]) : []
                emit(.historicalChunk(unix: unix, trimCursor: trim, endData: endData, streams: streams))
                return
            case .complete:
                offloadStallWatchdogWorkItem?.cancel()
                offloadStallWatchdogWorkItem = nil
                pendingHistoryFrames.removeAll()
                if currentOffloadReceivedRecords {
                    emptySyncStreak = 0
                } else {
                    emptySyncStreak += 1
                }
                var diff = BleStateDiff()
                isOffloadingHistory = false
                diff.isOffloadingHistory = false
                diff.updateBacklogPagesBehind = true
                diff.backlogPagesBehind = 0
                pushDiff(diff)
                emit(.historicalComplete)
                return
            case .other:
                break
            }
        }

        if isOffloadingHistory && parsed.typeName == "HISTORICAL_DATA" {
            pendingHistoryFrames.append(parsed)
            // Refresh stall watchdog cleanly without churning every single frame (every 32 frames)
            if (pendingHistoryFrames.count & 31) == 0 {
                armOffloadStallWatchdog()
            }
            return
        }

        let streams = extractStreams(
            [parsed],
            deviceClockRef: sessionDeviceClockRef ?? nowUnix,
            wallClockRef: sessionWallClockRef ?? nowUnix,
            family: activeFamily
        )
        if let lastHR = streams.hr.last {
            publishThrottledHr(lastHR.bpm)
        }
        if let batt = streams.battery.last, let soc = batt.soc {
            let pct = Int(soc.rounded())
            var diff = BleStateDiff()
            diff.updateLatestBatteryPercent = true
            diff.latestBatteryPercent = pct
            if let ch = batt.charging {
                diff.isCharging = ch
                if !ch {
                    diff.updateBatteryPackPercent = true
                    diff.batteryPackPercent = nil
                }
            }
            pushDiff(diff)
            emit(.battery(percent: pct, millivolts: batt.mv, charging: batt.charging, timestamp: Date()))
        }
        if !streams.hr.isEmpty || !streams.rr.isEmpty || !streams.skinTemp.isEmpty || !streams.battery.isEmpty || !streams.events.isEmpty {
            emit(.liveFrame(frame: parsed, streams: streams))
        }
    }

    private func publishThrottledHr(_ bpm: Int) {
        let now = Date().timeIntervalSince1970
        guard bpm != lastPublishedHrBpm || (now - lastPublishedHrAt) >= 1.5 else { return }
        lastPublishedHrBpm = bpm
        lastPublishedHrAt = now
        var diff = BleStateDiff()
        diff.updateLatestHeartRate = true
        diff.latestHeartRate = bpm
        pushDiff(diff)
    }

    // MARK: - CBCentralManagerDelegate (Synchronous on `bleQueue`!)

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let state = central.state
        var diff = BleStateDiff()
        diff.bluetoothState = state
        pushDiff(diff)

        switch state {
        case .poweredOn:
            if let restoredConnected = pendingRestoredConnectedPeripheral {
                pendingRestoredConnectedPeripheral = nil
                attachAlreadyConnectedPeripheral(restoredConnected)
                return
            }
            if let restoredPending = pendingRestoredConnectPeripheral {
                pendingRestoredConnectPeripheral = nil
                connectPeripheral(restoredPending, model: targetModel, reason: "Reconectando WHOOP restaurada")
                return
            }
            if pendingManualScan {
                pendingManualScan = false
                if !attemptPersistentReconnect(for: targetModel, allowFallbackScan: false) {
                    beginServiceFilteredScan(services: Self.allWhoopScanServices)
                }
                return
            }
            if autoReconnectEnabled && !userRequestedDisconnect && lastKnownStrapUUID != nil {
                _ = attemptPersistentReconnect(for: targetModel, allowFallbackScan: true)
            }
        case .poweredOff, .resetting:
            resetTransientLinkState(clearPeripheral: false)
            setConnectionState(.disconnected)
        default:
            break
        }
    }

    #if os(iOS)
    func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
        let restored = (dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral]) ?? []
        guard let p = restored.first else { return }

        // MUST attach delegate & strong reference SYNCHRONOUSLY before willRestoreState returns!
        self.peripheral = p
        p.delegate = self
        let idStr = p.identifier.uuidString
        self.lastKnownStrapUUID = idStr
        UserDefaults.standard.set(idStr, forKey: Self.lastStrapUUIDKey)
        if let name = p.name, !name.isEmpty {
            self.strapName = name
            UserDefaults.standard.set(name, forKey: Self.lastStrapNameKey)
        }
        let restoredModel = WhoopModel.persisted
        self.targetModel = restoredModel
        self.connectedModel = restoredModel
        self.activeFamily = restoredModel.deviceFamily
        self.reassembler = Reassembler(family: self.activeFamily)
        self.autoReconnectEnabled = true
        self.userRequestedDisconnect = false

        var diff = BleStateDiff()
        diff.updateLastKnownStrapUUID = true
        diff.lastKnownStrapUUID = idStr
        diff.updateConnectedModel = true
        diff.connectedModel = restoredModel
        diff.updateStrapName = true
        diff.strapName = self.strapName
        diff.autoReconnectEnabled = true
        pushDiff(diff)

        emit(.log("Enlace WHOOP restaurado en segundo plano: \(p.name ?? restoredModel.displayName)"))

        if p.state == .connected {
            if central.state == .poweredOn {
                attachAlreadyConnectedPeripheral(p)
            } else {
                pendingRestoredConnectedPeripheral = p
                setConnectionState(.discovering)
            }
        } else {
            // Defer `central.connect` until `centralManagerDidUpdateState(.poweredOn)` — never call connect while .unknown!
            if central.state == .poweredOn {
                connectPeripheral(p, model: restoredModel, reason: "Reconectando WHOOP restaurada")
            } else {
                pendingRestoredConnectPeripheral = p
                setConnectionState(.connecting)
            }
        }
    }
    #endif

    func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        let serviceUUIDs = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID]) ?? []
        let uuidStrings = serviceUUIDs.map { $0.uuidString.lowercased() }
        let detectedModel: WhoopModel
        if uuidStrings.contains(DeviceFamily.whoop5.serviceUUIDString) {
            detectedModel = .whoop5mg
        } else if uuidStrings.contains(DeviceFamily.whoop4.serviceUUIDString) {
            detectedModel = .whoop4
        } else {
            detectedModel = targetModel
        }
        connectPeripheral(peripheral, model: detectedModel, reason: "Conectando")
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        let idStr = peripheral.identifier.uuidString
        lastKnownStrapUUID = idStr
        UserDefaults.standard.set(idStr, forKey: Self.lastStrapUUIDKey)
        if let name = peripheral.name, !name.isEmpty {
            strapName = name
            UserDefaults.standard.set(name, forKey: Self.lastStrapNameKey)
        }
        autoReconnectEnabled = true
        userRequestedDisconnect = false
        failToConnectAttempts = 0
        UserDefaults.standard.set(true, forKey: Self.autoReconnectKey)

        self.peripheral = peripheral
        peripheral.delegate = self
        bondProbeSent = false
        bondRetryCount = 0
        connectHandshakeDone = false
        setConnectionState(.discovering)

        var diff = BleStateDiff()
        diff.updateLastKnownStrapUUID = true
        diff.lastKnownStrapUUID = idStr
        diff.updateStrapName = true
        diff.strapName = strapName
        diff.autoReconnectEnabled = true
        pushDiff(diff)

        peripheral.discoverServices(Self.allDiscoverServices)
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        let msg = error?.localizedDescription ?? "error desconocido"
        resetTransientLinkState(clearPeripheral: false)
        emit(.log("Reintentando conexión WHOOP (\(msg))"))

        guard autoReconnectEnabled, !userRequestedDisconnect, central.state == .poweredOn else {
            setConnectionState(.disconnected)
            return
        }

        failToConnectAttempts += 1
        let delaySec: Double = min(Double(failToConnectAttempts) * 3.0, 12.0)
        setConnectionState(.connecting)
        let target = peripheral
        failReconnectWorkItem?.cancel()
        let retry = DispatchWorkItem { [weak self] in
            guard let self, self.autoReconnectEnabled, !self.userRequestedDisconnect else { return }
            guard let central = self.central, central.state == .poweredOn else { return }
            self.peripheral = target
            target.delegate = self
            central.connect(target, options: Self.persistentConnectOptions())
        }
        failReconnectWorkItem = retry
        bleQueue.asyncAfter(deadline: .now() + delaySec, execute: retry)
    }

    #if os(iOS)
    func centralManager(
        _ central: CBCentralManager,
        didDisconnectPeripheral peripheral: CBPeripheral,
        timestamp: CFAbsoluteTime,
        isReconnecting: Bool,
        error: (any Error)?
    ) {
        handleDisconnect(central: central, peripheral: peripheral, systemIsReconnecting: isReconnecting, error: error)
    }
    #endif

    func centralManager(
        _ central: CBCentralManager,
        didDisconnectPeripheral peripheral: CBPeripheral,
        error: Error?
    ) {
        handleDisconnect(central: central, peripheral: peripheral, systemIsReconnecting: false, error: error)
    }

    private func handleDisconnect(
        central: CBCentralManager,
        peripheral: CBPeripheral,
        systemIsReconnecting: Bool,
        error: Error?
    ) {
        let msg = error?.localizedDescription
        let shouldPersistReconnect = autoReconnectEnabled && !userRequestedDisconnect && central.state == .poweredOn
        resetTransientLinkState(clearPeripheral: !shouldPersistReconnect)

        if shouldPersistReconnect {
            // Keep strong reference + re-arm pending connect SYNCHRONOUSLY before iOS suspends the process!
            self.peripheral = peripheral
            peripheral.delegate = self
            setConnectionState(.connecting)
            if systemIsReconnecting {
                emit(.log("Enlace WHOOP pausado · iOS reconectando automáticamente en segundo plano"))
            } else {
                central.connect(peripheral, options: Self.persistentConnectOptions())
                emit(.log("WHOOP desconectada\(msg.map { " (\($0))" } ?? "") · Reconexión automática armada"))
            }
        } else {
            setConnectionState(.disconnected)
            emit(.log("WHOOP desconectada\(msg.map { ": \($0)" } ?? "")"))
        }
    }

    // MARK: - CBPeripheralDelegate (Synchronous on `bleQueue`!)

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard error == nil, let services = peripheral.services else { return }
        detectFamilyFromServices(services)
        for service in services {
            peripheral.discoverCharacteristics(nil, for: service)
        }
    }

    func peripheral(
        _ peripheral: CBPeripheral,
        didDiscoverCharacteristicsFor service: CBService,
        error: Error?
    ) {
        guard error == nil, let chars = service.characteristics else { return }
        let cmdUUID = CBUUID(string: activeFamily.commandCharacteristicUUIDString)
        for c in chars {
            if c.uuid == cmdUUID {
                commandCharacteristic = c
            } else if c.properties.contains(.notify) || c.properties.contains(.indicate) {
                peripheral.setNotifyValue(true, for: c)
            }

            if c.uuid == WhoopBLEReader.batteryLevelUUID
                || c.uuid == WhoopBLEReader.disModelNumberUUID
                || c.uuid == WhoopBLEReader.disSerialNumberUUID
                || c.uuid == WhoopBLEReader.disHardwareRevisionUUID {
                peripheral.readValue(for: c)
            }
        }

        if commandCharacteristic != nil, !bondProbeSent, !connectHandshakeDone {
            sendInitialBondOrHello()
        }
    }

    func peripheral(
        _ peripheral: CBPeripheral,
        didWriteValueFor characteristic: CBCharacteristic,
        error: Error?
    ) {
        if let errText = error?.localizedDescription {
            emit(.log("Write error en \(characteristic.uuid.uuidString): \(errText)"))
            completeInFlightWrite()
            // If initial bond/hello write failed transiently (e.g. lock-screen encryption pause), retry once cleanly!
            if !connectHandshakeDone && bondRetryCount < 2 {
                bondRetryCount += 1
                bondProbeSent = false
                handshakeRetryWorkItem?.cancel()
                let retry = DispatchWorkItem { [weak self] in
                    guard let self, !self.connectHandshakeDone, self.commandCharacteristic != nil else { return }
                    self.sendInitialBondOrHello()
                }
                handshakeRetryWorkItem = retry
                bleQueue.asyncAfter(deadline: .now() + 2.0, execute: retry)
            }
            return
        }

        if characteristic.uuid == CBUUID(string: activeFamily.commandCharacteristicUUIDString) {
            if !connectHandshakeDone {
                completeInFlightWrite()
                runPostBondHandshake()
            } else {
                completeInFlightWrite()
            }
        }
    }

    func peripheral(
        _ peripheral: CBPeripheral,
        didUpdateValueFor characteristic: CBCharacteristic,
        error: Error?
    ) {
        guard error == nil, let data = characteristic.value else { return }
        let bytes = [UInt8](data)
        let uuid = characteristic.uuid

        if uuid == WhoopBLEReader.heartRateMeasurementUUID {
            if let parsed = StandardHeartRate.parse(bytes) {
                let rrMs = (activeFamily == .whoop5) ? parsed.rrRawTicks : parsed.rr
                publishThrottledHr(parsed.hr)
                emit(.standardHeartRate(bpm: parsed.hr, rrMs: rrMs, contact: parsed.contact, timestamp: Date()))
            }
            return
        }

        if uuid == WhoopBLEReader.batteryLevelUUID, let pct = bytes.first {
            let pctInt = Int(pct)
            var diff = BleStateDiff()
            diff.updateLatestBatteryPercent = true
            diff.latestBatteryPercent = pctInt
            pushDiff(diff)
            emit(.battery(percent: pctInt, millivolts: nil, charging: nil, timestamp: Date()))
            return
        }

        if uuid == WhoopBLEReader.disModelNumberUUID
            || uuid == WhoopBLEReader.disSerialNumberUUID
            || uuid == WhoopBLEReader.disHardwareRevisionUUID {
            let text = String(bytes: bytes, encoding: .utf8)?.trimmingCharacters(in: .controlCharacters)
            if uuid == WhoopBLEReader.disModelNumberUUID { disModel = text }
            if uuid == WhoopBLEReader.disSerialNumberUUID { disSerial = text }
            if uuid == WhoopBLEReader.disHardwareRevisionUUID { disHardwareRev = text }
            emit(.deviceInfo(model: disModel, serial: disSerial, hardwareRevision: disHardwareRev))
            return
        }

        // Custom WHOOP service fragmented notification -> Reassembler -> parseFrame (100% off main thread!)
        let completeFrames = reassembler.feed(bytes)
        for frame in completeFrames {
            handleCompleteFrame(frame)
        }
    }
}
