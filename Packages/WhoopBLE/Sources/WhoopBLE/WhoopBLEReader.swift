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
    /// Live ~437 Hz raw green-LED AC-coupled PPG optical batch decoded from WHOOP 4.0 (`1921`)
    /// during an explicit user-opened Optical PPG Monitor session.
    case rawOptical(batch: WhoopOpticalBatch, timestamp: Date)
    /// Decoded response to read-only `GET_BODY_LOCATION_AND_STATUS` (cmd 84 / 0x54).
    case bodyLocation(WhoopBodyLocationReading)
    /// Decoded response to `GET_ALARM_TIME` (cmd 67) confirming what wake epoch is stored in strap firmware.
    case alarmReadback(WhoopAlarmReadbackOutcome, targetEpochSec: Int?, timestamp: Date)
    /// Decoded response to read-only `GET_EXTENDED_BATTERY_INFO` (cmd 98) with optional WHOOP 4.0 voltage.
    case extendedBattery(voltageV: Double?, report: String, timestamp: Date)
    /// Remote strap reboot command (`REBOOT_STRAP` cmd 29) dispatched by user.
    case rebootRequested(family: DeviceFamily, timestamp: Date)
    /// One historical offload chunk collected between `HISTORY_START` and `HISTORY_END`.
    /// When `persistedRowId != nil`, the chunk has ALREADY been durably journaled to SQLite WAL off the main thread
    /// and ACKed (`HISTORICAL_DATA_RESULT`) immediately so the strap streams at maximum BLE speed.
    case historicalChunk(unix: UInt32, trimCursor: UInt32, endData: [UInt8], streams: Streams, persistedRowId: Int64?)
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

    // Standard SIG UUIDs (nonisolated constants so BleCore background queue accesses them with zero Swift 6 warnings)
    public nonisolated static let heartRateServiceUUID      = CBUUID(string: "180D")
    public nonisolated static let heartRateMeasurementUUID  = CBUUID(string: "2A37")
    public nonisolated static let batteryServiceUUID        = CBUUID(string: "180F")
    public nonisolated static let batteryLevelUUID          = CBUUID(string: "2A19")
    public nonisolated static let deviceInfoServiceUUID     = CBUUID(string: "180A")
    public nonisolated static let disModelNumberUUID        = CBUUID(string: "2A24")
    public nonisolated static let disSerialNumberUUID       = CBUUID(string: "2A25")
    public nonisolated static let disHardwareRevisionUUID   = CBUUID(string: "2A27")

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
    @Published public private(set) var isLiveOpticalStreaming: Bool = false
    @Published public private(set) var latestBodyLocation: WhoopBodyLocationReading? = nil
    @Published public private(set) var firmwareVersion: String?
    @Published public private(set) var strapClockDriftSeconds: Int?
    @Published public private(set) var backlogPagesBehind: Int?
    @Published public private(set) var autoReconnectEnabled: Bool = true
    @Published public private(set) var lastKnownStrapUUID: String?

    public let readings: AsyncStream<WhoopReading>
    private let continuation: AsyncStream<WhoopReading>.Continuation
    private let core: BleCore

    @Published public private(set) var offloadChunksAckedThisSession: Int = 0
    @Published public private(set) var offloadProgress: Double? = nil
    @Published public private(set) var offloadCurrentChunkUnix: Int? = nil
    @Published public private(set) var offloadBatchIndex: Int = 1
    @Published public private(set) var offloadSessionStartBacklogPages: Int? = nil
    @Published public private(set) var offloadFramesThisSession: Int = 0
    @Published public private(set) var offloadPagesPerSecond: Double? = nil
    @Published public private(set) var offloadEstimatedSecondsRemaining: Int? = nil
    @Published public private(set) var lastSyncedChunkUnix: Int? = nil
    @Published public private(set) var lastDisconnectReasonText: String? = nil
    @Published public private(set) var pairingGuideHint: String? = nil
    @Published public private(set) var rapidReconnectPaused: Bool = false
    @Published public private(set) var encryptedBondVerified: Bool = false
    @Published public private(set) var helloSuppressedForStrap: Bool = false
    @Published public private(set) var stuckStrapDetected: Bool = false
    @Published public private(set) var lastSyncAttributionText: String? = nil
    @Published public private(set) var pendingSyncDiagnosticText: String? = nil
    @Published public private(set) var verifiedAlarmEpochSec: Int? = nil
    @Published public private(set) var alarmReadbackStatusText: String? = nil
    @Published public private(set) var extendedBatteryVoltageV: Double? = nil
    @Published public private(set) var extendedBatteryReport: String? = nil

    private static let lastStrapUUIDKey      = "improving_last_whoop_peripheral_uuid_v1"
    private static let lastStrapNameKey      = "improving_last_whoop_peripheral_name_v1"
    private static let autoReconnectKey      = "improving_whoop_auto_reconnect_v1"
    private static let lastSyncedChunkUnixKey = "improving_whoop_last_synced_chunk_unix_v1"
    private static let restoreIdentifier     = "com.improving.whoop.ble.central.v1"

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

    /// Pure per-characteristic frame reassembly helper (used by unit tests to verify interleaved
    /// CMD/EVENT/DATA BLE notifications never corrupt multi-fragment WHOOP historical frames).
    public nonisolated static func reassemblePerCharacteristic(
        _ packets: [(characteristicId: String, bytes: [UInt8])],
        family: DeviceFamily
    ) -> [[UInt8]] {
        var buffers: [String: Reassembler] = [:]
        var out: [[UInt8]] = []
        for pkt in packets {
            let r = buffers[pkt.characteristicId] ?? {
                let fresh = Reassembler(family: family)
                buffers[pkt.characteristicId] = fresh
                return fresh
            }()
            out.append(contentsOf: r.feed(pkt.bytes))
        }
        return out
    }

    /// Number of serialized BLE writes currently queued behind the in-flight command.
    public var pendingQueuedCommandCount: Int { core.pendingQueuedCommandCountSnapshot }

    public convenience override init() {
        self.init(startCentralManager: true)
    }

    public init(startCentralManager: Bool) {
        var cont: AsyncStream<WhoopReading>.Continuation!
        // Use .unbounded so bursts of live telemetry or historical frames NEVER drop a .historicalChunk ACK!
        self.readings = AsyncStream<WhoopReading>(bufferingPolicy: .unbounded) { cont = $0 }
        self.continuation = cont

        let savedUUID = UserDefaults.standard.string(forKey: Self.lastStrapUUIDKey)
        let savedName = UserDefaults.standard.string(forKey: Self.lastStrapNameKey)
        let savedAuto: Bool = UserDefaults.standard.object(forKey: Self.autoReconnectKey) as? Bool ?? true
        let savedModel = WhoopModel.persisted
        let savedSyncedUnix = UserDefaults.standard.integer(forKey: Self.lastSyncedChunkUnixKey)
        let maxPlausibleUnix = Int(Date().timeIntervalSince1970) + 86_400

        self.lastKnownStrapUUID = savedUUID
        self.strapName = savedName
        self.connectedModel = savedUUID != nil ? savedModel : nil
        self.autoReconnectEnabled = savedAuto
        self.lastSyncedChunkUnix = (savedUUID != nil && savedSyncedUnix > 1_700_000_000 && savedSyncedUnix <= maxPlausibleUnix) ? savedSyncedUnix : nil
        self.helloSuppressedForStrap = HelloSuppressionStore.suppressed(savedUUID)
        if let fwKey = FirmwareAttribution.prefKey(peripheralId: savedUUID) {
            self.firmwareVersion = FirmwareAttribution.resolve(
                live: nil,
                perDevice: UserDefaults.standard.string(forKey: fwKey),
                legacyGlobal: nil,
                pairedCount: savedUUID != nil ? 1 : 0
            )
        }
        if let syncKey = LastSyncAttribution.prefKey(peripheralId: savedUUID) {
            let perDev = UserDefaults.standard.double(forKey: syncKey)
            let legacy = UserDefaults.standard.double(forKey: "improving_whoop_last_backfill_epoch_v1")
            if let resolved = LastSyncAttribution.resolve(
                perDevice: perDev > 0 ? perDev : nil,
                legacyGlobal: legacy > 0 ? legacy : nil,
                pairedCount: savedUUID != nil ? 1 : 0
            ) {
                self.lastSyncAttributionText = Self.formatSyncAttribution(epoch: resolved)
            }
        }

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

    /// Manually re-arms auto-reconnect and clears any rapid bond-loop pause or stale pairing hint.
    public func retryConnectionClearingPause(model: WhoopModel? = nil) {
        autoReconnectEnabled = true
        rapidReconnectPaused = false
        pairingGuideHint = nil
        core.retryConnectionClearingPause(for: model)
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

    public func resetSyncWatermarks() {
        core.resetSyncWatermarks()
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

    /// Start live ~437 Hz green-LED raw optical PPG streaming (WHOOP 4.0 variant `1921`).
    /// Safely refused during historical offload or live VBT 100 Hz IMU streaming, and auto-stopped on disconnect/background.
    public func startLiveOpticalStream() {
        core.setLiveOpticalStream(enabled: true)
    }

    /// Stop live ~437 Hz raw optical PPG streaming (`ENABLE_OPTICAL_DATA [0x00]` + `SEND_R10_R11_REALTIME [0x00]`)
    /// so the strap immediately returns to low-power flash-safe telemetry.
    public func stopLiveOpticalStream() {
        core.setLiveOpticalStream(enabled: false)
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

    /// Thread-safe ACK entry (dispatches onto the dedicated BLE queue) callable right after a durable
    /// background commit, so `HISTORICAL_DATA_RESULT` never waits behind the main actor.
    public nonisolated func ackHistoricalChunkFromAnyThread(endData: [UInt8]) {
        core.ackHistoricalChunk(endData: endData)
    }

    /// Registers a fast off-main-actor durable chunk journaler (e.g. SQLite WAL `INSERT` < 0.2 ms)
    /// so `WhoopBLEReader` persists and ACKs every `HISTORY_END` chunk directly off `@MainActor`.
    public func setImmediateChunkPersistHandler(_ handler: (@Sendable (_ streams: Streams, _ family: DeviceFamily) -> Int64?)?) {
        core.setImmediateChunkPersistHandler(handler)
    }

    /// Registers a zero-parse, zero-JSON binary raw-frame journaler (`WhoopRawChunkEnvelope` -> SQLite WAL rowId)
    /// so `CMD 23` ACK fires in < 0.3 ms while full biometric decoding runs concurrently on `chunkDecodeQueue`.
    public func setImmediateRawChunkPersistHandler(_ handler: (@Sendable (_ envelope: WhoopRawChunkEnvelope) -> Int64?)?) {
        core.setImmediateRawChunkPersistHandler(handler)
    }

    /// Ask the strap to abort an in-progress historical offload without trimming unacked chunks.
    public func abortHistoricalData() {
        core.abortHistoricalData()
    }

    /// Trigger a crisp double-tap haptic vibration test on the connected strap.
    public func sendHapticTest() {
        core.sendHapticPattern(.doubleTap, loops: nil)
    }

    /// Trigger one of the 7 native WHOOP 4.0 preset haptic patterns (`RUN_HAPTICS_PATTERN` cmd 79),
    /// with automatic Maverick notification-buzz fallback on WHOOP 5.0 / MG.
    /// Silently suppressed while historical offload is active so ATT traffic is never contended.
    public func sendHapticPattern(_ pattern: WhoopHapticPattern, loops: Int? = nil) {
        core.sendHapticPattern(pattern, loops: loops)
    }

    /// Stop any currently playing haptic pattern on the strap (`STOP_HAPTICS` cmd 122).
    public func stopHaptics() {
        core.stopHaptics()
    }

    /// Send read-only `GET_BODY_LOCATION_AND_STATUS` (cmd 84 / 0x54) to inspect strap body-placement detection.
    public func probeBodyLocationAndStatus() {
        core.probeBodyLocationAndStatus()
    }

    /// Rename the BLE advertising name on WHOOP 4.0 (`SET_ADVERTISING_NAME_HARVARD`, cmd 77).
    /// Name is clamped cleanly to ≤ 24 UTF-8 bytes; WHOOP 4.0 reboots to apply the new name.
    @discardableResult
    public func renameStrapHarvard(_ name: String) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, connectionState == .ready, !isOffloadingHistory else { return false }
        core.renameStrapHarvard(trimmed)
        return true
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

    /// Read back the currently stored firmware alarm slot (`GET_ALARM_TIME` cmd 67) to verify persistence.
    public func verifyStrapAlarm() {
        guard connectionState == .ready else { return }
        core.verifyStrapAlarm()
    }

    /// Trigger the stored firmware alarm immediately (`RUN_ALARM` cmd 68) as a wake-motor test.
    public func runStrapAlarmNow() {
        guard connectionState == .ready else { return }
        core.runStrapAlarmNow()
    }

    /// Query read-only extended battery & pack diagnostics (`GET_EXTENDED_BATTERY_INFO` cmd 98).
    public func probeExtendedBatteryAndPack() {
        guard connectionState == .ready else { return }
        core.probeExtendedBatteryAndPack()
    }

    /// Request a user-confirmed remote strap reboot (`REBOOT_STRAP` cmd 29) to recover a stuck clock/firmware.
    public func rebootStrap() {
        guard connectionState == .ready else { return }
        core.rebootStrap()
    }

    private nonisolated static func formatSyncAttribution(epoch: Double) -> String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "es_ES")
        fmt.dateFormat = "d MMM · HH:mm"
        return "Último sync: \(fmt.string(from: Date(timeIntervalSince1970: epoch)))"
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
        if let v = diff.isLiveOpticalStreaming, v != isLiveOpticalStreaming { isLiveOpticalStreaming = v }
        if diff.updateLatestBodyLocation, diff.latestBodyLocation != latestBodyLocation { latestBodyLocation = diff.latestBodyLocation }
        if diff.updateFirmwareVersion, diff.firmwareVersion != firmwareVersion { firmwareVersion = diff.firmwareVersion }
        if diff.updateStrapClockDriftSeconds, diff.strapClockDriftSeconds != strapClockDriftSeconds { strapClockDriftSeconds = diff.strapClockDriftSeconds }
        if diff.updateBacklogPagesBehind, diff.backlogPagesBehind != backlogPagesBehind { backlogPagesBehind = diff.backlogPagesBehind }
        if let v = diff.autoReconnectEnabled, v != autoReconnectEnabled { autoReconnectEnabled = v }
        if diff.updateLastKnownStrapUUID, diff.lastKnownStrapUUID != lastKnownStrapUUID { lastKnownStrapUUID = diff.lastKnownStrapUUID }
        if let v = diff.offloadChunksAcked, v != offloadChunksAckedThisSession { offloadChunksAckedThisSession = v }
        if diff.updateOffloadProgress, diff.offloadProgress != offloadProgress { offloadProgress = diff.offloadProgress }
        if diff.updateOffloadCurrentChunkUnix, diff.offloadCurrentChunkUnix != offloadCurrentChunkUnix { offloadCurrentChunkUnix = diff.offloadCurrentChunkUnix }
        if let v = diff.offloadBatchIndex, v != offloadBatchIndex { offloadBatchIndex = v }
        if diff.updateOffloadSessionStartBacklogPages, diff.offloadSessionStartBacklogPages != offloadSessionStartBacklogPages { offloadSessionStartBacklogPages = diff.offloadSessionStartBacklogPages }
        if let v = diff.offloadFramesThisSession, v != offloadFramesThisSession { offloadFramesThisSession = v }
        if diff.updateOffloadThroughput {
            if diff.offloadPagesPerSecond != offloadPagesPerSecond { offloadPagesPerSecond = diff.offloadPagesPerSecond }
            if diff.offloadEstimatedSecondsRemaining != offloadEstimatedSecondsRemaining { offloadEstimatedSecondsRemaining = diff.offloadEstimatedSecondsRemaining }
        }
        if diff.updateLastSyncedChunkUnix, diff.lastSyncedChunkUnix != lastSyncedChunkUnix { lastSyncedChunkUnix = diff.lastSyncedChunkUnix }
        if diff.updateLastDisconnectReason, diff.lastDisconnectReasonText != lastDisconnectReasonText { lastDisconnectReasonText = diff.lastDisconnectReasonText }
        if diff.updatePairingGuideHint, diff.pairingGuideHint != pairingGuideHint { pairingGuideHint = diff.pairingGuideHint }
        if let v = diff.rapidReconnectPaused, v != rapidReconnectPaused { rapidReconnectPaused = v }
        if let v = diff.encryptedBondVerified, v != encryptedBondVerified { encryptedBondVerified = v }
        if let v = diff.helloSuppressedForStrap, v != helloSuppressedForStrap { helloSuppressedForStrap = v }
        if let v = diff.stuckStrapDetected, v != stuckStrapDetected { stuckStrapDetected = v }
        if diff.updateLastSyncAttribution, diff.lastSyncAttributionText != lastSyncAttributionText { lastSyncAttributionText = diff.lastSyncAttributionText }
        if diff.updatePendingSyncDiagnostic, diff.pendingSyncDiagnosticText != pendingSyncDiagnosticText { pendingSyncDiagnosticText = diff.pendingSyncDiagnosticText }
        if diff.updateVerifiedAlarm {
            if diff.verifiedAlarmEpochSec != verifiedAlarmEpochSec { verifiedAlarmEpochSec = diff.verifiedAlarmEpochSec }
            if diff.alarmReadbackStatusText != alarmReadbackStatusText { alarmReadbackStatusText = diff.alarmReadbackStatusText }
        }
        if diff.updateExtendedBattery {
            if diff.extendedBatteryVoltageV != extendedBatteryVoltageV { extendedBatteryVoltageV = diff.extendedBatteryVoltageV }
            if diff.extendedBatteryReport != extendedBatteryReport { extendedBatteryReport = diff.extendedBatteryReport }
        }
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
    var isLiveOpticalStreaming: Bool? = nil
    var updateLatestBodyLocation: Bool = false
    var latestBodyLocation: WhoopBodyLocationReading? = nil
    var updateFirmwareVersion: Bool = false
    var firmwareVersion: String? = nil
    var updateStrapClockDriftSeconds: Bool = false
    var strapClockDriftSeconds: Int? = nil
    var updateBacklogPagesBehind: Bool = false
    var backlogPagesBehind: Int? = nil
    var autoReconnectEnabled: Bool? = nil
    var updateLastKnownStrapUUID: Bool = false
    var lastKnownStrapUUID: String? = nil
    var offloadChunksAcked: Int? = nil
    var updateOffloadProgress: Bool = false
    var offloadProgress: Double? = nil
    var updateOffloadCurrentChunkUnix: Bool = false
    var offloadCurrentChunkUnix: Int? = nil
    var offloadBatchIndex: Int? = nil
    var updateOffloadSessionStartBacklogPages: Bool = false
    var offloadSessionStartBacklogPages: Int? = nil
    var offloadFramesThisSession: Int? = nil
    var updateOffloadThroughput: Bool = false
    var offloadPagesPerSecond: Double? = nil
    var offloadEstimatedSecondsRemaining: Int? = nil
    var updateLastSyncedChunkUnix: Bool = false
    var lastSyncedChunkUnix: Int? = nil
    var updateLastDisconnectReason: Bool = false
    var lastDisconnectReasonText: String? = nil
    var updatePairingGuideHint: Bool = false
    var pairingGuideHint: String? = nil
    var rapidReconnectPaused: Bool? = nil
    var encryptedBondVerified: Bool? = nil
    var helloSuppressedForStrap: Bool? = nil
    var stuckStrapDetected: Bool? = nil
    var updateLastSyncAttribution: Bool = false
    var lastSyncAttributionText: String? = nil
    var updatePendingSyncDiagnostic: Bool = false
    var pendingSyncDiagnosticText: String? = nil
    var updateVerifiedAlarm: Bool = false
    var verifiedAlarmEpochSec: Int? = nil
    var alarmReadbackStatusText: String? = nil
    var updateExtendedBattery: Bool = false
    var extendedBatteryVoltageV: Double? = nil
    var extendedBatteryReport: String? = nil
}

// MARK: - Dedicated Background-Queue CoreBluetooth Engine (100% Off-Main-Thread!)

private final class BleCore: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate, @unchecked Sendable {

    private struct QueuedWrite {
        let bytes: [UInt8]
        let withResponse: Bool
        let label: String
    }

    private let bleQueue = DispatchQueue(label: "com.improving.whoop.ble.queue", qos: .userInitiated)
    private let chunkPersistQueue = DispatchQueue(label: "com.improving.whoop.chunk.persist", qos: .userInitiated)
    private let chunkDecodeQueue = DispatchQueue(label: "com.improving.whoop.chunk.decode", qos: .utility)
    private let continuation: AsyncStream<WhoopReading>.Continuation
    var onStateDiff: ((BleStateDiff) -> Void)?
    private var immediateChunkPersistHandler: (@Sendable (_ streams: Streams, _ family: DeviceFamily) -> Int64?)? = nil
    private var immediateRawChunkPersistHandler: (@Sendable (_ envelope: WhoopRawChunkEnvelope) -> Int64?)? = nil

    private static let lastStrapUUIDKey  = "improving_last_whoop_peripheral_uuid_v1"
    private static let lastStrapNameKey  = "improving_last_whoop_peripheral_name_v1"
    private static let autoReconnectKey  = "improving_whoop_auto_reconnect_v1"
    private static let lastBackfillAtKey = "improving_whoop_last_backfill_epoch_v1"
    private static let lastSyncedChunkUnixKey = "improving_whoop_last_synced_chunk_unix_v1"
    private static let lastSyncedTrimCursorKey = "improving_whoop_last_synced_trim_v1"
    private static let extendedBatteryPrevPayloadKey = "improving_whoop_ext_batt_prev_hex_v1"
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
    private var pendingRestoredForceResubscribe: Bool = false

    // Per-link protocol state (one Reassembler per notify characteristic UUID so interleaved CMD/EVENT/DATA
    // notifications NEVER corrupt fragmented multi-packet HISTORICAL_DATA or HISTORY_END frames!)
    private var reassemblers: [CBUUID: Reassembler] = [:]
    private var commandSeq: UInt8 = 1
    private var bondProbeSent: Bool = false
    private var bondRetryCount: Int = 0
    private var connectHandshakeDone: Bool = false
    private var gotClockReplyThisLink: Bool = false
    private var gotDataRangeReplyThisLink: Bool = false
    private var autoOffloadDispatchedThisLink: Bool = false
    private var clockCorrectionAttemptedThisLink: Bool = false
    private var isOffloadingHistory: Bool = false
    private var liveImuStreamingEnabled: Bool = false
    private var liveOpticalStreamingEnabled: Bool = false
    private var activeHapticWorkItems: [DispatchWorkItem] = []
    private var lastBodyLocationPayloadHex: String? = nil
    /// Raw undecoded historical frame bytes buffered at ~1 µs/packet on `bleQueue` and persisted+decoded off `bleQueue`.
    private var pendingRawHistoryFrames: [[UInt8]] = []
    private var inFlightChunkPersistCount: Int = 0
    private var inFlightChunkDecodeCount: Int = 0
    private var deferredCompletePending: Bool = false
    private var deferredFinishPending: Bool = false
    private var offloadLinkGen: UInt64 = 0
    private var sentR10R11QuiesceThisLink: Bool = false
    private var offloadSessionStartedAt: TimeInterval? = nil
    private var lastOffloadUiPushAt: TimeInterval = 0
    private var lastPersistedWatermarkChunkCount: Int = 0
    private var watermarkDefaultsDirty: Bool = false
    private var lastAckEndData: [UInt8]? = nil
    private var ackRetryCountForCurrentChunk: Int = 0
    private var preferConfirmedAckThisLink: Bool = false
    private var commandQueue: [QueuedWrite] = []
    private var isWriteInFlight: Bool = false
    private var failToConnectAttempts: Int = 0

    // Timers & watchdogs on `bleQueue`
    private var writeWatchdogWorkItem: DispatchWorkItem?
    private var pendingAutoOffloadWorkItem: DispatchWorkItem?
    private var offloadStallWatchdogWorkItem: DispatchWorkItem?
    private var ackRetryWorkItem: DispatchWorkItem?
    private var handshakeRetryWorkItem: DispatchWorkItem?
    private var failReconnectWorkItem: DispatchWorkItem?
    private var rapidReconnectWorkItem: DispatchWorkItem?
    private var stableLinkWorkItem: DispatchWorkItem?
    private var autoContinueWorkItem: DispatchWorkItem?
    private var liveHrStaleWorkItem: DispatchWorkItem?
    private var periodicBackfillTimer: DispatchSourceTimer?

    // Strap metadata, disconnect-loop detectors & backfill pacing
    private var disModel: String?
    private var disSerial: String?
    private var disHardwareRev: String?
    private var sessionDeviceClockRef: Int?
    private var sessionWallClockRef: Int?
    private var sessionOldestUnix: Int?
    private var sessionNewestUnix: Int?
    private var strapClockDriftSeconds: Int?
    private var lastKnownBacklogPages: Int? = nil
    /// Authoritative hardware `pagesBehind` strictly from `GET_DATA_RANGE` (NEVER live-decremented by `trimCursor`),
    /// so post-batch `shouldLaunchFollowUpBatch` compares hardware range vs hardware range without false premature stops.
    private var lastHardwareRangeBacklogPages: Int? = nil
    private var lastBatchTrimAdvanced: Bool = false
    private var sessionRingWritePage: Int? = nil
    private var sessionRingReadPage: Int? = nil
    private var sessionRingCapacity: Int? = nil
    private var offloadSessionStartReadPage: Int? = nil
    private var lastBackfillAt: TimeInterval?
    private var lastSyncedChunkUnixValue: Int?
    private var lastSyncedTrimCursorValue: UInt32?
    private var emptySyncStreak: Int = 0
    private var currentOffloadReceivedRecords: Bool = false
    private var currentSessionLastTrim: UInt32? = nil
    private var lastSessionCompletedTrim: UInt32? = nil
    private var autoContinueCountThisLink: Int = 0
    private var lastPublishedHrBpm: Int?
    private var lastPublishedHrAt: TimeInterval = 0
    private var liveHrSanitizer = WhoopLiveHrSanitizer()
    private var linkUpSince: TimeInterval? = nil
    private var bondedAt: TimeInterval? = nil
    private var realtimeArmedAt: TimeInterval? = nil
    private var offloadChunksAckedCount: Int = 0
    private var offloadChunksInBatchCount: Int = 0
    private var offloadFramesCount: Int = 0
    private var offloadBatchIndexValue: Int = 1
    private var offloadSessionStartBacklogPages: Int? = nil
    private var offloadFirstChunkUnix: Int? = nil
    private var offloadCurrentChunkUnix: Int? = nil
    private var lastReportedOffloadProgress: Double? = nil
    private var autoContinuePending: Bool = false
    private var pagesBeforeAutoContinueProbe: Int? = nil
    private var deferredInfoCommandsPending: Bool = false
    private var lastOffloadInterruptedByDisconnect: Bool = false
    private var rapidDropStreak: Int = 0
    private var standardHRFallback: Bool = false
    private var pendingManualSyncRequested: Bool = false
    private var rapidReconnectPaused: Bool = false
    private var postBondLoop = WhoopPostBondLoopDetector()
    private var marginalRadio = WhoopMarginalRadioDetector()
    private var stuckStrapDetector = StuckStrapDetector(stuckAfterSeconds: 3600, behindGapSeconds: 300)
    private var deferredPostBondReadCharacteristics: [CBCharacteristic] = []

    // Bond re-proving, hello suppression, IMU fail-safe, alarm readback & extended battery probe state (all on `bleQueue`)
    private var didBond: Bool = false
    private var encryptedBond: Bool = false
    private var lastBondedPeripheralUUID: UUID? = nil
    private var helloOutstanding: Bool = false
    private var helloSentAtEpoch: TimeInterval? = nil
    private var consecutiveHelloRefusals: Int = 0
    private var isUserInitiatedConnect: Bool = false
    private var lastLiveImuStoppedAt: TimeInterval = 0
    private var lastUnexpectedImuStopAt: TimeInterval = 0
    private var lastArmedAlarmTargetEpoch: Int? = nil
    private var extendedBatteryTimeoutWorkItem: DispatchWorkItem? = nil
    private var rebootWatchdogWorkItem: DispatchWorkItem? = nil
    private var rebootPendingAt: TimeInterval? = nil
    private var lastPendingSyncFlag: Bool? = nil
    private var gattTreeLoggedThisLink: Bool = false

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
        self.reassemblers = [:]
        self.lastBackfillAt = UserDefaults.standard.object(forKey: Self.lastBackfillAtKey) as? TimeInterval
        let savedUnix = UserDefaults.standard.integer(forKey: Self.lastSyncedChunkUnixKey)
        let maxPlausibleUnix = Int(Date().timeIntervalSince1970) + 86_400
        self.lastSyncedChunkUnixValue = (savedUnix > 1_700_000_000 && savedUnix <= maxPlausibleUnix) ? savedUnix : nil
        if let savedTrim = UserDefaults.standard.object(forKey: Self.lastSyncedTrimCursorKey) as? NSNumber {
            self.lastSyncedTrimCursorValue = savedTrim.uint32Value
        }
        super.init()
    }

    func startCentralManager() {
        if let savedUnix = self.lastSyncedChunkUnixValue {
            var initDiff = BleStateDiff()
            initDiff.updateLastSyncedChunkUnix = true
            initDiff.lastSyncedChunkUnix = savedUnix
            self.pushDiff(initDiff)
        }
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
            self.isUserInitiatedConnect = true
            self.failToConnectAttempts = 0
            self.rapidDropStreak = 0
            self.rapidReconnectPaused = false
            self.standardHRFallback = false
            self.lastOffloadInterruptedByDisconnect = false
            self.postBondLoop.reset()
            self.marginalRadio.reset()
            UserDefaults.standard.set(true, forKey: Self.autoReconnectKey)
            self.failReconnectWorkItem?.cancel()
            self.rapidReconnectWorkItem?.cancel()
            var clearDiff = BleStateDiff()
            clearDiff.autoReconnectEnabled = true
            clearDiff.rapidReconnectPaused = false
            clearDiff.updatePairingGuideHint = true
            clearDiff.pairingGuideHint = nil
            self.pushDiff(clearDiff)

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
            guard self.autoReconnectEnabled, !self.userRequestedDisconnect, !self.rapidReconnectPaused else { return }
            guard let central = self.central, central.state == .poweredOn else { return }
            guard self.connectionState == .idle || self.connectionState == .disconnected else { return }
            self.isManualFreshScan = false
            _ = self.attemptPersistentReconnect(for: model ?? self.targetModel, allowFallbackScan: allowFallbackScan)
        }
    }

    func retryConnectionClearingPause(for model: WhoopModel?) {
        bleQueue.async { [weak self] in
            guard let self else { return }
            if let model { self.targetModel = model }
            self.userRequestedDisconnect = false
            self.autoReconnectEnabled = true
            self.isUserInitiatedConnect = true
            self.rapidReconnectPaused = false
            self.rapidDropStreak = 0
            self.failToConnectAttempts = 0
            self.standardHRFallback = false
            self.lastOffloadInterruptedByDisconnect = false
            self.consecutiveHelloRefusals = 0
            HelloSuppressionStore.setSuppressed(self.lastKnownStrapUUID, false)
            self.postBondLoop.reset()
            self.marginalRadio.reset()
            self.failReconnectWorkItem?.cancel()
            self.rapidReconnectWorkItem?.cancel()
            UserDefaults.standard.set(true, forKey: Self.autoReconnectKey)

            var diff = BleStateDiff()
            diff.autoReconnectEnabled = true
            diff.rapidReconnectPaused = false
            diff.helloSuppressedForStrap = false
            diff.stuckStrapDetected = false
            diff.updatePairingGuideHint = true
            diff.pairingGuideHint = nil
            self.pushDiff(diff)

            guard let central = self.central, central.state == .poweredOn else {
                self.pendingManualScan = true
                self.setConnectionState(.connecting)
                return
            }
            if !self.attemptPersistentReconnect(for: model ?? self.targetModel, allowFallbackScan: true) {
                self.beginServiceFilteredScan(services: Self.allWhoopScanServices)
            }
        }
    }

    func setAppInBackground(_ inBackground: Bool) {
        bleQueue.async { [weak self] in
            guard let self else { return }
            let changed = (self.isAppInBackground != inBackground)
            self.isAppInBackground = inBackground
            guard changed else { return }

            if inBackground {
                if self.liveOpticalStreamingEnabled {
                    self.stopLiveOpticalStreamOnQueue(restoreRealtimeHr: false)
                }
                // Clear displayed live HR while backgrounded so unlocking after a workout NEVER shows a frozen stale value!
                self.clearPublishedHrOnQueue(resetSanitizer: true)
                // Pause noisy 1 Hz custom realtime HR notifications in background so iOS doesn't wake CPU
                // 3,600x/hour and kill the process; the strap keeps banking 100% of samples in onboard flash
                // and delivers them via EVENT prompts + periodic historical offload!
                if self.connectionState == .ready, self.commandCharacteristic != nil, !self.isOffloadingHistory {
                    self.sendCommandOnQueue(.toggleRealtimeHR, payload: [0x00], withResponse: false)
                }
            } else {
                // Returning to foreground: catch up any background minutes first; arm proprietary realtime HR
                // immediately whenever idle (even if backfill just refreshed GET_CLOCK/GET_DATA_RANGE or was throttled!).
                if self.connectionState == .ready, self.commandCharacteristic != nil {
                    self.triggerBackfillOnQueue(trigger: .foreground)
                    if !self.isOffloadingHistory && !self.liveImuStreamingEnabled && !self.standardHRFallback {
                        self.realtimeArmedAt = Date().timeIntervalSince1970
                        self.sendCommandOnQueue(.toggleRealtimeHR, payload: [0x01], withResponse: true)
                    }
                } else if self.autoReconnectEnabled, !self.userRequestedDisconnect, !self.rapidReconnectPaused, self.lastKnownStrapUUID != nil {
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
            if manual {
                if self.connectionState != .ready {
                    self.pendingManualSyncRequested = true
                    if self.rapidReconnectPaused {
                        self.retryConnectionClearingPause(for: self.targetModel)
                    } else if self.connectionState == .idle || self.connectionState == .disconnected {
                        _ = self.attemptPersistentReconnect(for: self.targetModel, allowFallbackScan: true)
                    }
                    return
                }
            }
            self.triggerBackfillOnQueue(trigger: manual ? .manual : .foreground)
        }
    }

    func resetSyncWatermarks() {
        bleQueue.async { [weak self] in
            guard let self else { return }
            UserDefaults.standard.removeObject(forKey: Self.lastSyncedChunkUnixKey)
            UserDefaults.standard.removeObject(forKey: Self.lastSyncedTrimCursorKey)
            self.lastSyncedChunkUnixValue = nil
            self.lastSyncedTrimCursorValue = nil
            var diff = BleStateDiff()
            diff.updateLastSyncedChunkUnix = true
            diff.lastSyncedChunkUnix = nil
            self.pushDiff(diff)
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
            self.pendingManualSyncRequested = false
            self.rapidReconnectPaused = false
            self.rapidDropStreak = 0
            self.lastOffloadInterruptedByDisconnect = false
            self.pendingRestoredConnectedPeripheral = nil
            self.pendingRestoredConnectPeripheral = nil
            UserDefaults.standard.set(false, forKey: Self.autoReconnectKey)

            if forgetUUID {
                HelloSuppressionStore.setSuppressed(self.lastKnownStrapUUID, false)
                UserDefaults.standard.removeObject(forKey: Self.lastStrapUUIDKey)
                UserDefaults.standard.removeObject(forKey: Self.lastStrapNameKey)
                UserDefaults.standard.removeObject(forKey: Self.lastSyncedChunkUnixKey)
                UserDefaults.standard.removeObject(forKey: Self.lastSyncedTrimCursorKey)
                self.lastKnownStrapUUID = nil
                self.strapName = nil
                self.connectedModel = nil
                self.lastSyncedChunkUnixValue = nil
                self.lastSyncedTrimCursorValue = nil
                self.lastBondedPeripheralUUID = nil
                self.consecutiveHelloRefusals = 0
                self.stuckStrapDetector = StuckStrapDetector(stuckAfterSeconds: 3600, behindGapSeconds: 300)
            }

            self.central?.stopScan()
            if let p = self.peripheral {
                self.central?.cancelPeripheralConnection(p)
            }
            self.didBond = false
            self.encryptedBond = false
            self.helloOutstanding = false
            self.helloSentAtEpoch = nil
            self.isUserInitiatedConnect = false
            self.resetTransientLinkState(clearPeripheral: true)
            self.setConnectionState(.disconnected)

            var diff = BleStateDiff()
            diff.autoReconnectEnabled = false
            diff.encryptedBondVerified = false
            if forgetUUID {
                diff.helloSuppressedForStrap = false
                diff.stuckStrapDetected = false
                diff.updateLastKnownStrapUUID = true
                diff.lastKnownStrapUUID = nil
                diff.updateStrapName = true
                diff.strapName = nil
                diff.updateConnectedModel = true
                diff.connectedModel = nil
                diff.updateLastSyncedChunkUnix = true
                diff.lastSyncedChunkUnix = nil
                diff.updateLastSyncAttribution = true
                diff.lastSyncAttributionText = nil
                diff.updateVerifiedAlarm = true
                diff.verifiedAlarmEpochSec = nil
                diff.alarmReadbackStatusText = nil
                diff.updateExtendedBattery = true
                diff.extendedBatteryVoltageV = nil
                diff.extendedBatteryReport = nil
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
                if self.liveOpticalStreamingEnabled {
                    self.stopLiveOpticalStreamOnQueue(restoreRealtimeHr: false)
                }
                if self.isOffloadingHistory {
                    self.isOffloadingHistory = false
                    self.pendingRawHistoryFrames.removeAll()
                    self.ackRetryWorkItem?.cancel()
                    self.ackRetryWorkItem = nil
                    self.lastAckEndData = nil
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
                    // WHOOP 4.0 fw 41.17.6.0: cmd 106 (SET_IMU_DATA_STREAM) takes `[0x01, 0x01]`;
                    // cmd 107 is GET_IMU_DATA_STREAM (read-only), NOT an optical toggle!
                    self.sendCommandOnQueue(.toggleRealtimeHR, payload: [0x00], withResponse: true)
                    self.sendCommandOnQueue(.startRawData, payload: [0x01], withResponse: true)
                    self.sendCommandOnQueue(.toggleIMUMode, payload: [0x01, 0x01], withResponse: true)
                    self.sendCommandOnQueue(.sendR10R11Realtime, payload: [0x01], withResponse: true)
                case .whoop5:
                    self.sendCommandOnQueue(.startRawData, payload: [0x01], withResponse: true)
                    self.sendCommandOnQueue(.toggleIMUMode, payload: [0x01, 0x01], withResponse: true)
                }
                self.emit(.log("IMU 100 Hz (6 ejes) activado en \(self.connectedModel?.displayName ?? "WHOOP")"))
            } else {
                let wasEnabled = self.liveImuStreamingEnabled
                self.liveImuStreamingEnabled = false
                self.lastLiveImuStoppedAt = Date().timeIntervalSince1970
                var diff = BleStateDiff()
                diff.isLiveImuStreaming = false
                self.pushDiff(diff)
                guard wasEnabled else { return }
                switch self.activeFamily {
                case .whoop4:
                    self.sendCommandOnQueue(.sendR10R11Realtime, payload: [0x00], withResponse: true)
                    self.sendCommandOnQueue(.toggleIMUMode, payload: [0x01, 0x00], withResponse: true)
                    self.sendCommandOnQueue(.stopRawData, payload: [0x01], withResponse: true)
                case .whoop5:
                    self.sendCommandOnQueue(.toggleIMUMode, payload: [0x01, 0x00], withResponse: true)
                    self.sendCommandOnQueue(.stopRawData, payload: [0x01], withResponse: true)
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
            self.triggerBackfillOnQueue(trigger: manual ? .manual : .periodic)
        }
    }

    func setImmediateChunkPersistHandler(_ handler: (@Sendable (_ streams: Streams, _ family: DeviceFamily) -> Int64?)?) {
        bleQueue.async { [weak self] in
            self?.immediateChunkPersistHandler = handler
        }
    }

    func setImmediateRawChunkPersistHandler(_ handler: (@Sendable (_ envelope: WhoopRawChunkEnvelope) -> Int64?)?) {
        bleQueue.async { [weak self] in
            self?.immediateRawChunkPersistHandler = handler
        }
    }

    func ackHistoricalChunk(endData: [UInt8]) {
        bleQueue.async { [weak self] in
            self?.ackHistoricalChunkOnBleQueue(endData: endData)
        }
    }

    private func ackHistoricalChunkOnBleQueue(endData: [UInt8]) {
        guard endData.count >= 8 else {
            if isOffloadingHistory {
                emit(.log("⚠ HISTORY_END sin bloque endData válido (\(endData.count) B)"))
            }
            return
        }
        let payload: [UInt8] = [0x01] + Array(endData.prefix(8))
        offloadChunksAckedCount += 1

        // Send confirmed CMD 23 (`withResponse: true`, ~15-30 ms ATT RTT with hardware delivery guarantee)
        // matching NOOP macOS/Android & proven WHOOP 4.0 firmware behavior — ZERO silent `.withoutResponse` drops!
        if isOffloadingHistory {
            armOffloadStallWatchdog()
        }
        lastAckEndData = endData
        ackRetryCountForCurrentChunk = 0
        sendCommandOnQueue(.historicalDataResult, payload: payload, withResponse: true)
        armAckRetryTimer(expectedEndData: endData, usedFastNoResponse: false)

        pushCoalescedOffloadUiDiff(force: offloadChunksAckedCount <= 2)
    }

    /// Coalesces offload progress, remaining pages, cursor timestamp, and throughput/ETA into a single
    /// `BleStateDiff` at <= 4 Hz (`0.25s`), eliminating 3x-per-chunk `@MainActor` / Combine storms during large backlogs.
    private func pushCoalescedOffloadUiDiff(force: Bool) {
        let nowTs = Date().timeIntervalSince1970
        guard force || (nowTs - lastOffloadUiPushAt) >= 0.25 else { return }
        lastOffloadUiPushAt = nowTs
        let nowUnix = Int(nowTs)
        let nextProg = WhoopOffloadProgressCalculator.computeProgress(
            oldestUnix: sessionOldestUnix,
            firstChunkUnix: offloadFirstChunkUnix,
            newestUnix: sessionNewestUnix,
            wallNowUnix: nowUnix,
            currentChunkUnix: offloadCurrentChunkUnix,
            startBacklogPages: offloadSessionStartBacklogPages,
            currentBacklogPages: lastKnownBacklogPages,
            chunksAckedInSession: offloadChunksAckedCount,
            framesInSession: offloadFramesCount,
            previousProgress: lastReportedOffloadProgress
        )
        var diff = BleStateDiff()
        diff.offloadChunksAcked = offloadChunksAckedCount
        diff.offloadFramesThisSession = offloadFramesCount
        if let curU = offloadCurrentChunkUnix {
            diff.updateOffloadCurrentChunkUnix = true
            diff.offloadCurrentChunkUnix = curU
        }
        if let remP = lastKnownBacklogPages {
            diff.updateBacklogPagesBehind = true
            diff.backlogPagesBehind = remP
        }
        if lastReportedOffloadProgress.map({ nextProg - $0 >= 0.002 }) ?? true {
            lastReportedOffloadProgress = nextProg
            diff.updateOffloadProgress = true
            diff.offloadProgress = nextProg
        }
        if let started = offloadSessionStartedAt,
           let stats = WhoopOffloadProgressCalculator.estimateThroughputAndEta(
               startBacklogPages: offloadSessionStartBacklogPages,
               currentBacklogPages: lastKnownBacklogPages,
               elapsedSeconds: max(0.0, nowTs - started)
           ) {
            diff.updateOffloadThroughput = true
            diff.offloadPagesPerSecond = stats.pagesPerSecond
            diff.offloadEstimatedSecondsRemaining = stats.estimatedSecondsRemaining
        }
        pushDiff(diff)
    }

    /// Fast in-session ACK re-probe (`1.0s` for `.withoutResponse`, `2.5s` for `.withResponse`): if a single
    /// `.withoutResponse` ACK is dropped on a noisy link, resend the exact same idempotent `CMD 23` payload
    /// with `.withResponse` (up to 2 times) and auto-adapt for the rest of the link without aborting offload!
    private func armAckRetryTimer(expectedEndData: [UInt8], usedFastNoResponse: Bool) {
        ackRetryWorkItem?.cancel()
        guard isOffloadingHistory, expectedEndData.count >= 8 else { return }
        let retryDelay = WhoopOffloadProgressCalculator.ackRetryDelaySeconds(usedFastNoResponse: usedFastNoResponse)
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.isOffloadingHistory, self.lastAckEndData == expectedEndData else { return }
            guard self.ackRetryCountForCurrentChunk < 2 else { return }
            self.ackRetryCountForCurrentChunk += 1
            if usedFastNoResponse {
                // Auto-adapt to confirmed writes for the rest of this link if the strap didn't respond to fast ACK
                self.preferConfirmedAckThisLink = true
            }
            let payload: [UInt8] = [0x01] + Array(expectedEndData.prefix(8))
            self.sendCommandOnQueue(.historicalDataResult, payload: payload, withResponse: true)
            self.armAckRetryTimer(expectedEndData: expectedEndData, usedFastNoResponse: false)
        }
        ackRetryWorkItem = item
        bleQueue.asyncAfter(deadline: .now() + retryDelay, execute: item)
    }

    func abortHistoricalData() {
        bleQueue.async { [weak self] in
            guard let self else { return }
            self.offloadLinkGen &+= 1
            self.flushWatermarkDefaultsIfNeeded()
            self.isOffloadingHistory = false
            self.autoContinuePending = false
            self.deferredCompletePending = false
            self.deferredFinishPending = false
            self.inFlightChunkPersistCount = 0
            self.inFlightChunkDecodeCount = 0
            self.autoContinueWorkItem?.cancel()
            self.autoContinueWorkItem = nil
            self.ackRetryWorkItem?.cancel()
            self.ackRetryWorkItem = nil
            self.lastAckEndData = nil
            self.pendingRawHistoryFrames.removeAll()
            self.offloadStallWatchdogWorkItem?.cancel()
            self.lastReportedOffloadProgress = nil
            self.offloadSessionStartedAt = nil
            var diff = BleStateDiff()
            diff.isOffloadingHistory = false
            diff.updateOffloadProgress = true
            diff.offloadProgress = nil
            diff.updateOffloadThroughput = true
            diff.offloadPagesPerSecond = nil
            diff.offloadEstimatedSecondsRemaining = nil
            self.pushDiff(diff)
            self.sendCommandOnQueue(.abortHistoricalTransmits, payload: [0x00], withResponse: false)
            self.armRealtimeHrIfIdle()
        }
    }

    func setLiveOpticalStream(enabled: Bool) {
        bleQueue.async { [weak self] in
            guard let self else { return }
            if enabled {
                guard self.peripheral != nil, self.commandCharacteristic != nil else {
                    self.emit(.log("No se pudo abrir el monitor óptico PPG: WHOOP no conectada"))
                    return
                }
                guard self.activeFamily == .whoop4 else {
                    self.emit(.log("Monitor óptico PPG 437 Hz disponible actualmente solo en WHOOP 4.0"))
                    return
                }
                guard !self.isOffloadingHistory else {
                    self.emit(.log("Espera a que termine la descarga histórica antes de abrir el monitor óptico PPG"))
                    return
                }
                guard !self.liveImuStreamingEnabled else {
                    self.emit(.log("Monitor óptico PPG pausado durante sesión VBT IMU 100 Hz"))
                    return
                }
                self.liveOpticalStreamingEnabled = true
                self.sentR10R11QuiesceThisLink = false
                var diff = BleStateDiff()
                diff.isLiveOpticalStreaming = true
                self.pushDiff(diff)
                self.sendCommandOnQueue(.toggleIMUMode, payload: [0x01, 0x00], withResponse: true)
                self.sendCommandOnQueue(.startRawData, payload: [0x01], withResponse: true)
                self.sendCommandOnQueue(.sendR10R11Realtime, payload: [0x01], withResponse: true)
                self.emit(.log("Monitor óptico PPG (~437 Hz) activado en WHOOP 4.0"))
            } else {
                self.stopLiveOpticalStreamOnQueue(restoreRealtimeHr: !self.isAppInBackground)
            }
        }
    }

    private func stopLiveOpticalStreamOnQueue(restoreRealtimeHr: Bool) {
        let wasEnabled = self.liveOpticalStreamingEnabled
        self.liveOpticalStreamingEnabled = false
        self.lastLiveImuStoppedAt = Date().timeIntervalSince1970
        var diff = BleStateDiff()
        diff.isLiveOpticalStreaming = false
        self.pushDiff(diff)
        guard wasEnabled, self.peripheral != nil, self.commandCharacteristic != nil else { return }
        if self.activeFamily == .whoop4 {
            self.sendCommandOnQueue(.sendR10R11Realtime, payload: [0x00], withResponse: true)
            self.sendCommandOnQueue(.stopRawData, payload: [0x01], withResponse: true)
        } else {
            self.sendCommandOnQueue(.toggleOpticalMode, payload: [0x01, 0x00], withResponse: true)
            self.sendCommandOnQueue(.stopRawData, payload: [0x01], withResponse: true)
        }
        if restoreRealtimeHr && !self.isOffloadingHistory && !self.liveImuStreamingEnabled {
            self.sendCommandOnQueue(.toggleRealtimeHR, payload: [0x01], withResponse: true)
        }
        self.emit(.log("Monitor óptico PPG detenido (stream raw apagado)"))
    }

    private func cancelPendingHapticSequenceOnQueue() {
        for item in activeHapticWorkItems {
            item.cancel()
        }
        activeHapticWorkItems.removeAll(keepingCapacity: true)
    }

    func sendHapticPattern(_ pattern: WhoopHapticPattern, loops: Int?) {
        bleQueue.async { [weak self] in
            guard let self else { return }
            guard self.peripheral != nil, self.commandCharacteristic != nil else {
                self.emit(.log("No se pudo vibrar: WHOOP no conectada"))
                return
            }
            guard self.connectHandshakeDone else {
                self.emit(.log("Vibración omitida: enlace cifrado WHOOP aún no verificado"))
                return
            }
            guard !self.isOffloadingHistory else {
                // Avoid competing with active CMD 23 historical ACK writes
                return
            }
            self.cancelPendingHapticSequenceOnQueue()
            switch self.activeFamily {
            case .whoop4:
                if let pulses = pattern.whoop4TimedPulses(explicitLoops: loops), !pulses.isEmpty {
                    // Precision timed rhythm: trigger 1-loop motor burst (cmd 79) and cut cleanly via STOP_HAPTICS (cmd 122)
                    // so every coaching cue feels crisp and distinct instead of a multi-second alarm buzz!
                    var offsetMs = 0
                    for step in pulses {
                        let startOffset = offsetMs
                        let stopOffset = offsetMs + max(step.onMs, 100)

                        if startOffset == 0 {
                            self.sendCommandOnQueue(
                                .runHapticsPattern,
                                payload: WhoopHapticPattern.whoop4TimedTriggerPayload,
                                withResponse: true
                            )
                        } else {
                            let startWork = DispatchWorkItem { [weak self] in
                                guard let self, self.peripheral != nil, self.commandCharacteristic != nil, !self.isOffloadingHistory else { return }
                                self.sendCommandOnQueue(
                                    .runHapticsPattern,
                                    payload: WhoopHapticPattern.whoop4TimedTriggerPayload,
                                    withResponse: true
                                )
                            }
                            self.activeHapticWorkItems.append(startWork)
                            self.bleQueue.asyncAfter(deadline: .now() + .milliseconds(startOffset), execute: startWork)
                        }

                        let stopWork = DispatchWorkItem { [weak self] in
                            guard let self, self.peripheral != nil, self.commandCharacteristic != nil, !self.isOffloadingHistory else { return }
                            self.sendCommandOnQueue(.stopHaptics, payload: [0x00], withResponse: true)
                        }
                        self.activeHapticWorkItems.append(stopWork)
                        self.bleQueue.asyncAfter(deadline: .now() + .milliseconds(stopOffset), execute: stopWork)

                        offsetMs = stopOffset + max(step.gapAfterMs, 0)
                    }
                    self.emit(.log("Vibración «\(pattern.spanishName)» (\(pattern.subtitle)) enviada a WHOOP 4.0"))
                } else {
                    self.sendCommandOnQueue(
                        .runHapticsPattern,
                        payload: pattern.whoop4Payload(loops: loops),
                        withResponse: true
                    )
                    self.emit(.log("Vibración «\(pattern.spanishName)» enviada a WHOOP 4.0"))
                }
            case .whoop5:
                let bytes = puffinCommandFrame(
                    cmd: 19,
                    seq: self.nextSeq(),
                    payload: MaverickHaptics.notificationBuzz(loops: pattern.maverickLoops(loops: loops))
                )
                self.enqueueWrite(bytes, withResponse: true, label: "Maverick Haptic \(pattern.spanishName)")
                self.emit(.log("Vibración «\(pattern.spanishName)» enviada a WHOOP 5.0 / MG"))
            }
        }
    }

    func stopHaptics() {
        bleQueue.async { [weak self] in
            guard let self else { return }
            self.cancelPendingHapticSequenceOnQueue()
            guard self.peripheral != nil, self.commandCharacteristic != nil, !self.isOffloadingHistory else { return }
            // WHOOP 5/MG 50.42.1.0 requires revision 1 (`[0x01]`); WHOOP 4.0 takes `[0x00]`.
            let stopPayload: [UInt8] = (self.activeFamily == .whoop5) ? [0x01] : [0x00]
            self.sendCommandOnQueue(.stopHaptics, payload: stopPayload, withResponse: true)
        }
    }

    func probeBodyLocationAndStatus() {
        bleQueue.async { [weak self] in
            guard let self else { return }
            guard self.peripheral != nil, self.commandCharacteristic != nil else {
                self.emit(.log("No se pudo consultar ubicación corporal: WHOOP no conectada"))
                return
            }
            guard !self.isOffloadingHistory else {
                self.emit(.log("Consulta de ubicación pospuesta durante descarga histórica"))
                return
            }
            let locPayload: [UInt8] = (self.activeFamily == .whoop5) ? [0x01] : [0x00]
            self.sendCommandOnQueue(.getBodyLocationAndStatus, payload: locPayload, withResponse: true)
            self.emit(.log("Consultando ubicación corporal (cmd 84)…"))
        }
    }

    func renameStrapHarvard(_ name: String) {
        bleQueue.async { [weak self] in
            guard let self else { return }
            guard self.peripheral != nil, self.commandCharacteristic != nil else {
                self.emit(.log("No se pudo renombrar: WHOOP no conectada"))
                return
            }
            guard !self.isOffloadingHistory else {
                self.emit(.log("Espera a que finalice la sincronización para renombrar la pulsera"))
                return
            }
            if self.liveOpticalStreamingEnabled {
                self.stopLiveOpticalStreamOnQueue(restoreRealtimeHr: false)
            }
            switch self.activeFamily {
            case .whoop4:
                let payload = WhoopCommand.advertisingNamePayload(name)
                self.sendCommandOnQueue(.setAdvertisingNameHarvard, payload: payload, withResponse: true)
                self.emit(.log("Nuevo nombre BLE «\(name)» enviado a WHOOP 4.0 (la pulsera se reiniciará para aplicarlo)"))
            case .whoop5:
                let payload = WhoopCommand.advertisingName5Payload(name)
                self.sendCommandOnQueue(.setAdvertisingName5, payload: payload, withResponse: true)
                self.sendCommandOnQueue(.getAdvertisingName5, payload: [0x01], withResponse: true)
                self.emit(.log("Nuevo nombre BLE «\(name)» enviado a WHOOP 5.0 / MG (cmd 140)"))
            }
        }
    }

    func setBroadcastHR(enabled: Bool) {
        bleQueue.async { [weak self] in
            guard let self, self.connectHandshakeDone, self.commandCharacteristic != nil else { return }
            switch self.activeFamily {
            case .whoop4:
                self.sendCommandOnQueue(.toggleGenericHRProfile, payload: [enabled ? 0x01 : 0x00], withResponse: true)
                self.emit(.log("Emisión FC BLE estándar \(enabled ? "activada" : "desactivada") en WHOOP 4.0"))
            case .whoop5:
                let payload: [UInt8] = [0x01] + Whoop5Config.namedConfigBody64(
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
            guard let self, self.connectionState == .ready, self.connectHandshakeDone, self.commandCharacteristic != nil else { return }
            let targetSec = wakeDate.timeIntervalSince1970
            let targetEpoch = Int(targetSec.rounded())
            self.lastArmedAlarmTargetEpoch = targetEpoch
            var diff = BleStateDiff()
            diff.updateVerifiedAlarm = true
            diff.verifiedAlarmEpochSec = nil
            diff.alarmReadbackStatusText = "Verificando alarma en firmware…"
            self.pushDiff(diff)
            switch self.activeFamily {
            case .whoop4:
                if self.strapClockDriftSeconds == nil || abs(self.strapClockDriftSeconds ?? 0) > 5 {
                    let nowU32 = UInt32(clamping: Int64(Date().timeIntervalSince1970.rounded()))
                    self.sendCommandOnQueue(.setClock, payload: WhoopCommand.setClockPayload(epochSec: nowU32), withResponse: true)
                    self.sendCommandOnQueue(.setClock, payload: WhoopCommand.setClockPayloadLegacy(epochSec: nowU32), withResponse: true)
                }
                let epochU32 = UInt32(clamping: Int64(targetSec.rounded()))
                self.sendCommandOnQueue(.setAlarmTime, payload: WhoopCommand.setAlarmPayload(epochSec: epochU32), withResponse: true)
                // Field-proven readback (cmd 67): SET ACK alone does not prove persistence on WHOOP 4.0.
                self.sendCommandOnQueue(.getAlarmTime, payload: [0x01], withResponse: true)
                self.emit(.log("Alarma háptica enviada a WHOOP 4.0 · leyendo confirmación (cmd 67)…"))
            case .whoop5:
                let wakeMs = Int64((targetSec * 1000.0).rounded())
                self.sendCommandOnQueue(.setAlarmTime, payload: AlarmPayload.setAlarmRev4(wakeEpochMs: wakeMs), withResponse: true)
                self.sendCommandOnQueue(.getAlarmTime, payload: AlarmPayload.getAlarmRev4(alarmId: 1), withResponse: true)
                self.emit(.log("Alarma háptica enviada a WHOOP 5.0 / MG · leyendo confirmación (cmd 67)…"))
            }
        }
    }

    func disableStrapAlarm() {
        bleQueue.async { [weak self] in
            guard let self, self.connectionState == .ready, self.connectHandshakeDone, self.commandCharacteristic != nil else { return }
            self.lastArmedAlarmTargetEpoch = nil
            switch self.activeFamily {
            case .whoop4:
                self.sendCommandOnQueue(.disableAlarm, payload: [0x01], withResponse: true)
                self.sendCommandOnQueue(.getAlarmTime, payload: [0x01], withResponse: true)
            case .whoop5:
                self.sendCommandOnQueue(.disableAlarm, payload: AlarmPayload.disableRev2(), withResponse: true)
                self.sendCommandOnQueue(.getAlarmTime, payload: AlarmPayload.getAlarmRev4(alarmId: 1), withResponse: true)
            }
            var diff = BleStateDiff()
            diff.updateVerifiedAlarm = true
            diff.verifiedAlarmEpochSec = nil
            diff.alarmReadbackStatusText = "Sin alarma armada en pulsera"
            self.pushDiff(diff)
            self.emit(.log("Alarma háptica desactivada en WHOOP"))
        }
    }

    func verifyStrapAlarm() {
        bleQueue.async { [weak self] in
            guard let self else { return }
            guard self.connectionState == .ready, self.connectHandshakeDone, self.commandCharacteristic != nil else {
                self.emit(.log("No se pudo verificar alarma: WHOOP no lista"))
                return
            }
            guard !self.isOffloadingHistory else {
                self.emit(.log("Verificación de alarma pospuesta durante descarga histórica"))
                return
            }
            switch self.activeFamily {
            case .whoop4:
                self.sendCommandOnQueue(.getAlarmTime, payload: [0x01], withResponse: true)
            case .whoop5:
                self.sendCommandOnQueue(.getAlarmTime, payload: AlarmPayload.getAlarmRev4(alarmId: 1), withResponse: true)
            }
            self.emit(.log("Consultando alarma guardada en firmware WHOOP (cmd 67)…"))
        }
    }

    func runStrapAlarmNow() {
        bleQueue.async { [weak self] in
            guard let self else { return }
            guard self.connectionState == .ready, self.connectHandshakeDone, self.commandCharacteristic != nil else {
                self.emit(.log("No se pudo probar alarma: WHOOP no lista"))
                return
            }
            guard !self.isOffloadingHistory else {
                self.emit(.log("Espera a que termine la sincronización para probar la alarma"))
                return
            }
            switch self.activeFamily {
            case .whoop4:
                self.sendCommandOnQueue(.runHapticsPattern, payload: [0x02, 0x02, 0x00, 0x00, 0x00], withResponse: true)
                self.sendCommandOnQueue(.runAlarm, payload: [0x01], withResponse: true)
                self.emit(.log("Prueba de motor de alarma (cmd 68 + 79) enviada a WHOOP 4.0"))
            case .whoop5:
                self.sendCommandOnQueue(.runAlarm, payload: AlarmPayload.runAlarmRev2(alarmId: 1), withResponse: true)
                self.emit(.log("Prueba de alarma almacenada (cmd 68 rev 2) enviada a WHOOP 5.0 / MG"))
            }
        }
    }

    func probeExtendedBatteryAndPack() {
        bleQueue.async { [weak self] in
            guard let self else { return }
            guard self.connectionState == .ready, self.connectHandshakeDone, self.commandCharacteristic != nil else {
                self.emit(.log("No se pudo consultar batería extendida: WHOOP no lista"))
                return
            }
            guard !self.isOffloadingHistory else {
                self.emit(.log("Consulta de batería extendida pospuesta durante descarga histórica"))
                return
            }
            self.extendedBatteryTimeoutWorkItem?.cancel()
            var waitDiff = BleStateDiff()
            waitDiff.updateExtendedBattery = true
            waitDiff.extendedBatteryVoltageV = nil
            let isW5 = (self.activeFamily == .whoop5)
            waitDiff.extendedBatteryReport = isW5
                ? "Consultando pack de batería WHOOP 5/MG (cmd 151)…"
                : "Consultando batería extendida y pack (cmd 98)…"
            self.pushDiff(waitDiff)
            if isW5 {
                self.sendCommandOnQueue(.getBatteryPackInfo, payload: [0x01], withResponse: true)
                self.emit(.log("Consultando pack de batería WHOOP 5/MG (cmd 151)…"))
            } else {
                self.sendCommandOnQueue(.getExtendedBatteryInfo, payload: [0x00], withResponse: true)
                self.emit(.log("Consultando batería extendida / voltaje del pack (cmd 98)…"))
            }

            let timeout = DispatchWorkItem { [weak self] in
                guard let self else { return }
                let cmdLabel = isW5 ? "cmd 151" : "cmd 98"
                let msg = "Sin respuesta de \(cmdLabel) tras 8 s (este firmware puede no exponer pack o estaba ocupado)."
                var tDiff = BleStateDiff()
                tDiff.updateExtendedBattery = true
                tDiff.extendedBatteryVoltageV = nil
                tDiff.extendedBatteryReport = msg
                self.pushDiff(tDiff)
                self.emit(.log(msg))
            }
            self.extendedBatteryTimeoutWorkItem = timeout
            self.bleQueue.asyncAfter(deadline: .now() + 8.0, execute: timeout)
        }
    }

    func rebootStrap() {
        bleQueue.async { [weak self] in
            guard let self else { return }
            guard self.connectionState == .ready, self.connectHandshakeDone, self.commandCharacteristic != nil else {
                self.emit(.log("No se pudo reiniciar: WHOOP no lista"))
                return
            }
            if self.isOffloadingHistory {
                self.sendCommandOnQueue(.abortHistoricalTransmits, payload: [0x00], withResponse: false)
                self.isOffloadingHistory = false
            }
            let family = self.activeFamily
            let payload: [UInt8] = (family == .whoop5) ? [] : [0x00]
            self.rebootPendingAt = Date().timeIntervalSince1970
            self.sendCommandOnQueue(.rebootStrap, payload: payload, withResponse: true)
            self.emit(.rebootRequested(family: family, timestamp: Date()))
            self.emit(.log("↻ Reinicio remoto (cmd 29) enviado a \(self.connectedModel?.displayName ?? "WHOOP") · esperando reinicio…"))

            self.rebootWatchdogWorkItem?.cancel()
            let wd = DispatchWorkItem { [weak self] in
                guard let self, self.rebootPendingAt != nil else { return }
                self.rebootPendingAt = nil
                self.emit(.log("Reinicio remoto (cmd 29): sin desconexión tras 12 s (algunos firmwares 4.0 ignoran cmd 29 por BLE)"))
            }
            self.rebootWatchdogWorkItem = wd
            self.bleQueue.asyncAfter(deadline: .now() + 12.0, execute: wd)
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
            let watchdogSec: TimeInterval
            if next.label == WhoopCommand.historicalDataResult.label {
                watchdogSec = 2.5
            } else if next.label == WhoopCommand.getBodyLocationAndStatus.label
                        || next.label == WhoopCommand.getHelloHarvard.label
                        || next.label == WhoopCommand.reportVersionInfo.label
                        || next.label == WhoopCommand.getHello.label {
                watchdogSec = 3.0
            } else {
                watchdogSec = 5.0
            }
            bleQueue.asyncAfter(deadline: .now() + watchdogSec, execute: item)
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
        reassemblers.removeAll()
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

    private func attachAlreadyConnectedPeripheral(_ p: CBPeripheral, forceResubscribe: Bool = false) {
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
                    } else if c.properties.contains(.notify) || c.properties.contains(.indicate) {
                        if activeFamily == .whoop4 && c.uuid == WhoopBLEReader.batteryLevelUUID {
                            // WHOOP 4.0 0x2A19 Battery Service is a 100% stub; real tenths-% comes from CMD 26 & EVENT 3.
                            continue
                        }
                        if forceResubscribe && c.isNotifying {
                            // iOS #613: restored peripherals often report isNotifying == true while dropping packets;
                            // force off -> on so bluetoothd genuinely re-establishes notification delivery!
                            p.setNotifyValue(false, for: c)
                        }
                        if forceResubscribe || !c.isNotifying {
                            p.setNotifyValue(true, for: c)
                        }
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
                reassemblers.removeAll()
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
        switch activeFamily {
        case .whoop4:
            bondProbeSent = true
            let bondProbe = WhoopCommand.getBatteryLevel.frame(seq: nextSeq(), payload: [0x00])
            enqueueWrite(bondProbe, withResponse: true, label: "WHOOP 4.0 Bond Probe")
        case .whoop5:
            let periphId = peripheral?.identifier.uuidString ?? lastKnownStrapUUID
            let suppressed = HelloSuppressionStore.suppressed(periphId)
            if !shouldSendClientHello(suppressedForDevice: suppressed, userInitiated: isUserInitiatedConnect) {
                bondProbeSent = true
                helloOutstanding = false
                helloSentAtEpoch = nil
                setConnectionState(.ready)
                var sDiff = BleStateDiff()
                sDiff.encryptedBondVerified = false
                sDiff.helloSuppressedForStrap = true
                sDiff.updatePairingGuideHint = true
                sDiff.pairingGuideHint = "WHOOP 5/MG en modo FC en directo: CLIENT_HELLO pausado para evitar desconexiones continuas. Pon la pulsera en modo emparejamiento y pulsa Conectar para reintentar."
                pushDiff(sDiff)
                emit(.log("WHOOP 5/MG: CLIENT_HELLO silenciado (FC estándar 0x2A37 activa sin caídas)"))
                return
            }
            bondProbeSent = true
            helloOutstanding = true
            helloSentAtEpoch = Date().timeIntervalSince1970
            enqueueWrite(DeviceFamily.whoop5ClientHello, withResponse: true, label: "WHOOP 5 CLIENT_HELLO")
        }
    }

    private func runPostBondHandshake() {
        guard !connectHandshakeDone else { return }
        connectHandshakeDone = true
        failToConnectAttempts = 0
        bondRetryCount = 0
        bondedAt = Date().timeIntervalSince1970
        setConnectionState(.ready)
        startPeriodicBackfillTimer()

        // Only reset rapid-drop / bond-loop / marginal-radio streaks after the link stays up >= 20s cleanly!
        stableLinkWorkItem?.cancel()
        let stableItem = DispatchWorkItem { [weak self] in
            guard let self, self.connectionState == .ready else { return }
            self.rapidDropStreak = 0
            self.postBondLoop.reset()
            self.marginalRadio.reset()
            var diff = BleStateDiff()
            diff.updatePairingGuideHint = true
            diff.pairingGuideHint = nil
            diff.rapidReconnectPaused = false
            self.pushDiff(diff)
        }
        stableLinkWorkItem = stableItem
        bleQueue.asyncAfter(deadline: .now() + 20.0, execute: stableItem)

        // Defer DIS / 5.0-only 0x2A19 reads AND info commands until `armRealtimeHrIfIdle()` so the ATT pipe
        // stays 100% clear on connect for `GET_CLOCK` -> `GET_DATA_RANGE` -> `SEND_HISTORICAL_DATA`!
        deferredInfoCommandsPending = true
        switch activeFamily {
        case .whoop4:
            sendCommandOnQueue(.getClock, payload: [0x00], withResponse: true)
            sendCommandOnQueue(.getDataRange, payload: [0x00], withResponse: true)
        case .whoop5:
            sendCommandOnQueue(.getClock5, payload: [0x01], withResponse: true)
            sendCommandOnQueue(.getBatteryLevel, payload: [0x00], withResponse: true)
            sendCommandOnQueue(.getDataRange, payload: [0x00], withResponse: true)
        }

        // Safety fallback (~2.5s post-bond): normally `triggerGatedHistoricalOffloadIfReady()`
        // launches after ~0.25s as soon as GET_CLOCK + GET_DATA_RANGE reply!
        pendingAutoOffloadWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.dispatchPostBondOffloadIfAllowed()
        }
        pendingAutoOffloadWorkItem = item
        bleQueue.asyncAfter(deadline: .now() + 2.5, execute: item)
    }

    private func sendSetClockNow(reasonDrift: Int) {
        guard peripheral != nil, commandCharacteristic != nil else { return }
        clockCorrectionAttemptedThisLink = true
        let nowSec = Date().timeIntervalSince1970
        let nowU32 = UInt32(clamping: Int64(floor(nowSec)))
        if activeFamily == .whoop5 {
            let frac = nowSec - floor(nowSec)
            let ticks = UInt16(clamping: Int((frac * 32_768.0).rounded(.down)))
            sendCommandOnQueue(.setClock5, payload: WhoopCommand.setClock5Payload(epochSec: nowU32, subsecTicks: ticks), withResponse: true)
            emit(.log("↻ Corrigiendo reloj interno WHOOP 5/MG (cmd 146 · desfase \(reasonDrift)s)"))
            sendCommandOnQueue(.getClock5, payload: [0x01], withResponse: true)
        } else {
            sendCommandOnQueue(.setClock, payload: WhoopCommand.setClockPayload(epochSec: nowU32), withResponse: true)
            // WHOOP 4.0 fw 41.17.x latches only the legacy 9-byte SET_CLOCK form; newer firmware latches 8-byte.
            sendCommandOnQueue(.setClock, payload: WhoopCommand.setClockPayloadLegacy(epochSec: nowU32), withResponse: true)
            emit(.log("↻ Corrigiendo reloj interno WHOOP (desfase \(reasonDrift)s)"))
            sendCommandOnQueue(.getClock, payload: [0x00], withResponse: true)
        }
    }

    private func triggerGatedHistoricalOffloadIfReady() {
        guard connectHandshakeDone, !autoOffloadDispatchedThisLink, !isOffloadingHistory, !liveImuStreamingEnabled else { return }
        // WHOOP 5.0/MG does not serve GET_CLOCK (realtime + historical carry real unix), so only gate on clock for 4.0.
        guard (activeFamily == .whoop5 || gotClockReplyThisLink) && gotDataRangeReplyThisLink else { return }
        // Brief 0.25s post-bond settle floor so notify channels are open before SEND_HISTORICAL_DATA.
        let sinceBond = bondedAt.map { Date().timeIntervalSince1970 - $0 } ?? 0
        if sinceBond < 0.25 {
            pendingAutoOffloadWorkItem?.cancel()
            let item = DispatchWorkItem { [weak self] in
                self?.dispatchPostBondOffloadIfAllowed()
            }
            pendingAutoOffloadWorkItem = item
            bleQueue.asyncAfter(deadline: .now() + max(0.05, 0.25 - sinceBond), execute: item)
            return
        }
        dispatchPostBondOffloadIfAllowed()
    }

    private func dispatchPostBondOffloadIfAllowed() {
        guard connectHandshakeDone, !autoOffloadDispatchedThisLink, !isOffloadingHistory, !liveImuStreamingEnabled else { return }
        if let drift = strapClockDriftSeconds, abs(drift) > 86_400 {
            if !clockCorrectionAttemptedThisLink {
                sendSetClockNow(reasonDrift: drift)
                emit(.log("⚠ Reloj WHOOP desincronizado (\(drift)s): corrección enviada, descarga pospuesta"))
                // Safety fallback: if GET_CLOCK after SET_CLOCK never replies, still run deferred info/battery/realtime HR!
                bleQueue.asyncAfter(deadline: .now() + 3.0) { [weak self] in
                    guard let self, self.connectionState == .ready, !self.isOffloadingHistory, !self.autoOffloadDispatchedThisLink else { return }
                    self.armRealtimeHrIfIdle()
                }
            } else {
                emit(.log("⚠ Reloj WHOOP sigue desincronizado (\(drift)s): descarga omitida, activando telemetría en vivo"))
                armRealtimeHrIfIdle()
            }
            return
        }

        let now = Date().timeIntervalSince1970
        let clockUntrusted = (strapClockDriftSeconds.map { abs($0) > 86_400 } ?? false)
        let manualRequested = pendingManualSyncRequested
        pendingManualSyncRequested = false
        let allowSingleDropResume = lastOffloadInterruptedByDisconnect && rapidDropStreak <= 1

        if autoContinueCountThisLink > 0, lastKnownBacklogPages == 0 {
            autoOffloadDispatchedThisLink = true
            pendingAutoOffloadWorkItem?.cancel()
            pendingAutoOffloadWorkItem = nil
            autoContinueCountThisLink = 0
            emit(.historicalComplete)
            return
        }

        let trigger: BackfillTrigger = manualRequested ? .manual : .connect
        let policyAllows = allowSingleDropResume || BackfillPolicy.shouldRun(
            trigger: trigger,
            now: now,
            lastBackfillAt: lastBackfillAt,
            emptyStreak: emptySyncStreak,
            clockUntrusted: clockUntrusted
        )
        autoOffloadDispatchedThisLink = true
        pendingAutoOffloadWorkItem?.cancel()
        pendingAutoOffloadWorkItem = nil

        guard policyAllows else {
            emit(.log("Sync WHOOP en enfriamiento tras reconexión (enlace estable; siguiente auto en breve)"))
            armRealtimeHrIfIdle()
            return
        }
        let nowUnixInt = Int(now)
        if WhoopIncrementalSyncGate.shouldSkipOffload(
            trigger: trigger,
            pagesBehind: lastKnownBacklogPages,
            newestUnix: sessionNewestUnix,
            lastSyncedChunkUnix: lastSyncedChunkUnixValue,
            nowUnix: nowUnixInt,
            hasFreshDataRange: gotDataRangeReplyThisLink
        ) {
            lastOffloadInterruptedByDisconnect = false
            lastBackfillAt = now
            UserDefaults.standard.set(now, forKey: Self.lastBackfillAtKey)
            armRealtimeHrIfIdle()
            if manualRequested {
                emit(.log("✓ WHOOP al día (sin datos nuevos pendientes)"))
                emit(.historicalComplete)
            }
            return
        }
        startHistoricalOffloadNow()
    }

    private func armRealtimeHrIfIdle() {
        guard connectionState == .ready, connectHandshakeDone, !isOffloadingHistory, !liveImuStreamingEnabled else { return }
        if let p = peripheral, !deferredPostBondReadCharacteristics.isEmpty {
            let charsToRead = deferredPostBondReadCharacteristics
            deferredPostBondReadCharacteristics.removeAll()
            for c in charsToRead where activeFamily == .whoop5 || c.uuid != WhoopBLEReader.batteryLevelUUID {
                p.readValue(for: c)
            }
        }
        if deferredInfoCommandsPending {
            deferredInfoCommandsPending = false
            switch activeFamily {
            case .whoop4:
                sendCommandOnQueue(.getHelloHarvard, payload: [0x00], withResponse: true)
                sendCommandOnQueue(.reportVersionInfo, payload: [0x00], withResponse: true)
                if !sentR10R11QuiesceThisLink {
                    sentR10R11QuiesceThisLink = true
                    sendCommandOnQueue(.sendR10R11Realtime, payload: [0x00], withResponse: true)
                }
            case .whoop5:
                sendCommandOnQueue(.getHello, payload: [0x01], withResponse: true)
            }
        }
        guard !isAppInBackground, !standardHRFallback else { return }
        realtimeArmedAt = Date().timeIntervalSince1970
        sendCommandOnQueue(.toggleRealtimeHR, payload: [0x01], withResponse: true)
    }

    private func triggerBackfillOnQueue(trigger: BackfillTrigger) {
        if isOffloadingHistory {
            if trigger == .manual {
                emit(.log("Descarga histórica WHOOP ya en curso"))
            }
            return
        }
        if liveImuStreamingEnabled {
            if trigger == .manual {
                emit(.log("Sincronización pausada durante sesión VBT 100 Hz"))
            }
            return
        }
        guard connectionState == .ready, connectHandshakeDone, commandCharacteristic != nil else {
            if trigger == .manual {
                emit(.log("WHOOP no lista para sincronizar (esperando enlace)"))
            }
            return
        }
        if trigger != .autoContinue {
            autoContinueCountThisLink = 0
        }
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
        autoContinueWorkItem?.cancel()
        autoContinueWorkItem = nil
        gotClockReplyThisLink = false
        gotDataRangeReplyThisLink = false
        lastKnownBacklogPages = nil
        lastHardwareRangeBacklogPages = nil
        sessionOldestUnix = nil
        sessionNewestUnix = nil
        autoOffloadDispatchedThisLink = false
        if trigger == .manual || trigger == .autoContinue {
            pendingManualSyncRequested = true
        }
        if trigger == .manual {
            // Allow manual sync to re-attempt SET_CLOCK if the strap clock drifted again
            clockCorrectionAttemptedThisLink = false
            emit(.log("Solicitando historial almacenado en WHOOP…"))
        }
        if activeFamily == .whoop4 {
            sendCommandOnQueue(.getClock, payload: [0x00], withResponse: true)
        }
        sendCommandOnQueue(.getDataRange, payload: [0x00], withResponse: true)
        // Gate offload behind fresh GET_CLOCK + GET_DATA_RANGE replies (2.5s safety fallback)
        pendingAutoOffloadWorkItem?.cancel()
        let fallbackItem = DispatchWorkItem { [weak self] in
            self?.dispatchPostBondOffloadIfAllowed()
        }
        pendingAutoOffloadWorkItem = fallbackItem
        bleQueue.asyncAfter(deadline: .now() + 2.5, execute: fallbackItem)
    }

    private func startHistoricalOffloadNow() {
        guard peripheral != nil, commandCharacteristic != nil, !liveImuStreamingEnabled, !liveOpticalStreamingEnabled else { return }
        if isOffloadingHistory && !autoContinuePending { return }
        pendingRawHistoryFrames.removeAll(keepingCapacity: true)
        deferredCompletePending = false
        ackRetryWorkItem?.cancel()
        ackRetryWorkItem = nil
        lastAckEndData = nil
        ackRetryCountForCurrentChunk = 0
        currentOffloadReceivedRecords = false
        currentSessionLastTrim = nil
        offloadChunksInBatchCount = 0
        autoContinuePending = false
        lastOffloadInterruptedByDisconnect = false
        let nowTs = Date().timeIntervalSince1970
        lastBackfillAt = nowTs
        UserDefaults.standard.set(nowTs, forKey: Self.lastBackfillAtKey)

        var diff = BleStateDiff()
        if autoContinueCountThisLink == 0 {
            offloadChunksAckedCount = 0
            offloadFramesCount = 0
            offloadBatchIndexValue = 1
            offloadFirstChunkUnix = nil
            offloadCurrentChunkUnix = nil
            offloadSessionStartBacklogPages = lastKnownBacklogPages
            offloadSessionStartReadPage = sessionRingReadPage
            offloadSessionStartedAt = nowTs
            lastOffloadUiPushAt = 0
            lastPersistedWatermarkChunkCount = 0
            lastReportedOffloadProgress = 0.0
            diff.offloadChunksAcked = 0
            diff.offloadFramesThisSession = 0
            diff.offloadBatchIndex = 1
            diff.updateOffloadCurrentChunkUnix = true
            diff.offloadCurrentChunkUnix = nil
            diff.updateOffloadSessionStartBacklogPages = true
            diff.offloadSessionStartBacklogPages = offloadSessionStartBacklogPages
            diff.updateOffloadProgress = true
            diff.offloadProgress = 0.0
            diff.updateOffloadThroughput = true
            diff.offloadPagesPerSecond = nil
            diff.offloadEstimatedSecondsRemaining = nil
            // Quiesce competing realtime streams with CONFIRMED writes BEFORE offload so WHOOP 4.0's depth-1 GATT RX
            // buffer NEVER drops them in an unconfirmed burst and 100% of BLE radio airtime goes to HISTORICAL_DATA!
            sendCommandOnQueue(.toggleRealtimeHR, payload: [0x00], withResponse: true)
            if activeFamily == .whoop4 && !sentR10R11QuiesceThisLink {
                sentR10R11QuiesceThisLink = true
                sendCommandOnQueue(.sendR10R11Realtime, payload: [0x00], withResponse: true)
            }
        } else {
            offloadBatchIndexValue = autoContinueCountThisLink + 1
            diff.offloadBatchIndex = offloadBatchIndexValue
        }
        isOffloadingHistory = true
        diff.isOffloadingHistory = true
        pushDiff(diff)
        armOffloadStallWatchdog()
        sendCommandOnQueue(.sendHistoricalData, payload: [0x00], withResponse: true)
    }

    private func probeFreshDataRangeAfterComplete() {
        guard connectionState == .ready, connectHandshakeDone, commandCharacteristic != nil, !liveImuStreamingEnabled, !liveOpticalStreamingEnabled else {
            requestCleanFinishWhenDecodesDrain()
            return
        }
        // Compare fresh GET_DATA_RANGE strictly against the previous hardware GET_DATA_RANGE count (NEVER live-decremented!).
        pagesBeforeAutoContinueProbe = lastHardwareRangeBacklogPages
        autoContinuePending = true
        autoOffloadDispatchedThisLink = true
        // Query fresh GET_DATA_RANGE with confirmed write so we NEVER decide on stale page counts!
        sendCommandOnQueue(.getDataRange, payload: [0x00], withResponse: true)
        autoContinueWorkItem?.cancel()
        let timeout = DispatchWorkItem { [weak self] in
            guard let self, self.autoContinuePending else { return }
            self.requestCleanFinishWhenDecodesDrain()
        }
        autoContinueWorkItem = timeout
        bleQueue.asyncAfter(deadline: .now() + 3.0, execute: timeout)
    }

    /// Ensures any in-flight background chunk decodes yield `.historicalChunk` strictly BEFORE `.historicalComplete`.
    private func requestCleanFinishWhenDecodesDrain() {
        if inFlightChunkPersistCount > 0 || inFlightChunkDecodeCount > 0 {
            deferredFinishPending = true
            return
        }
        finishHistoricalOffloadCleanly()
    }

    private func finishHistoricalOffloadCleanly() {
        flushWatermarkDefaultsIfNeeded()
        offloadStallWatchdogWorkItem?.cancel()
        offloadStallWatchdogWorkItem = nil
        ackRetryWorkItem?.cancel()
        ackRetryWorkItem = nil
        autoContinueWorkItem?.cancel()
        autoContinueWorkItem = nil
        autoContinuePending = false
        deferredCompletePending = false
        deferredFinishPending = false
        pagesBeforeAutoContinueProbe = nil
        autoContinueCountThisLink = 0
        lastAckEndData = nil
        pendingRawHistoryFrames.removeAll()

        var diff = BleStateDiff()
        isOffloadingHistory = false
        lastKnownBacklogPages = 0
        lastHardwareRangeBacklogPages = 0
        lastBatchTrimAdvanced = false
        lastReportedOffloadProgress = nil
        offloadFirstChunkUnix = nil
        offloadCurrentChunkUnix = nil
        offloadSessionStartReadPage = nil
        offloadSessionStartedAt = nil
        diff.isOffloadingHistory = false
        diff.updateBacklogPagesBehind = true
        diff.backlogPagesBehind = 0
        diff.updateOffloadProgress = true
        diff.offloadProgress = nil
        diff.updateOffloadCurrentChunkUnix = true
        diff.offloadCurrentChunkUnix = nil
        diff.updateOffloadThroughput = true
        diff.offloadPagesPerSecond = nil
        diff.offloadEstimatedSecondsRemaining = nil
        diff.updatePairingGuideHint = true
        diff.pairingGuideHint = nil
        diff.rapidReconnectPaused = false
        pushDiff(diff)

        lastOffloadInterruptedByDisconnect = false
        rapidDropStreak = 0
        postBondLoop.reset()
        marginalRadio.reset()
        let nowTs = Date().timeIntervalSince1970
        lastBackfillAt = nowTs
        UserDefaults.standard.set(nowTs, forKey: Self.lastBackfillAtKey)
        if currentOffloadReceivedRecords, let syncKey = LastSyncAttribution.prefKey(peripheralId: lastKnownStrapUUID) {
            UserDefaults.standard.set(nowTs, forKey: syncKey)
            let resolved = LastSyncAttribution.resolve(perDevice: nowTs, legacyGlobal: nowTs, pairedCount: 1)
            if let resolved {
                var syncDiff = BleStateDiff()
                syncDiff.updateLastSyncAttribution = true
                syncDiff.lastSyncAttributionText = Self.formatSyncAttributionOnQueue(epoch: resolved)
                syncDiff.stuckStrapDetected = false
                pushDiff(syncDiff)
            }
        }
        evaluatePendingSyncAndStuckOnQueue(site: PendingSyncDiagnostic.sitePostOffload, persistedRows: currentOffloadReceivedRecords)
        armRealtimeHrIfIdle()
        emit(.historicalComplete)
    }

    private static func formatSyncAttributionOnQueue(epoch: Double) -> String {
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "es_ES")
        fmt.dateFormat = "d MMM · HH:mm"
        return "Último sync: \(fmt.string(from: Date(timeIntervalSince1970: epoch)))"
    }

    private func evaluatePendingSyncAndStuckOnQueue(site: String, persistedRows: Bool?) {
        let now = Date().timeIntervalSince1970
        let futureDated = (strapClockDriftSeconds.map { $0 < -48 * 3600 } ?? false)
        let thresholdSec = 300
        let gap: Int?
        if let newest = sessionNewestUnix, let frontier = lastSyncedChunkUnixValue {
            gap = newest - frontier
        } else {
            gap = nil
        }
        let pendingNow: Bool
        if futureDated || persistedRows == false {
            pendingNow = false
        } else if let gap {
            pendingNow = gap > thresholdSec
        } else {
            pendingNow = (lastKnownBacklogPages ?? 0) > 64
        }
        let stuckByFrontier = stuckStrapDetector.observe(
            strapNewestTs: sessionNewestUnix,
            ourFrontierTs: lastSyncedChunkUnixValue,
            now: now
        )
        let stuckByEmptyStreak = (emptySyncStreak >= 3) && ((lastKnownBacklogPages ?? 0) > 64)
        let isStuck = stuckByFrontier || stuckByEmptyStreak

        var diff = BleStateDiff()
        var needsPush = false
        if lastPendingSyncFlag != pendingNow {
            lastPendingSyncFlag = pendingNow
            let diagLine = PendingSyncDiagnostic.line(
                pending: pendingNow,
                site: site,
                newestUnix: sessionNewestUnix,
                frontierUnix: lastSyncedChunkUnixValue,
                futureDated: futureDated,
                persistedRows: persistedRows,
                thresholdSec: thresholdSec
            )
            diff.updatePendingSyncDiagnostic = true
            diff.pendingSyncDiagnosticText = diagLine
            needsPush = true
            emit(.log(diagLine))
        }
        diff.stuckStrapDetected = isStuck
        needsPush = true
        if isStuck {
            emit(.log("⚠️ Pulsera WHOOP posiblemente atascada (sin avance tras múltiples descargas · prueba «Reiniciar WHOOP» en Ajustes)"))
        }
        if needsPush {
            pushDiff(diff)
        }
    }

    private func setOffloadingHistory(_ active: Bool) {
        guard isOffloadingHistory != active else { return }
        isOffloadingHistory = active
        var diff = BleStateDiff()
        diff.isOffloadingHistory = active
        if !active {
            diff.updateOffloadProgress = true
            diff.offloadProgress = nil
        }
        pushDiff(diff)
    }

    private func armOffloadStallWatchdog() {
        offloadStallWatchdogWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.isOffloadingHistory else { return }
            self.flushWatermarkDefaultsIfNeeded()
            self.pendingRawHistoryFrames.removeAll(keepingCapacity: true)
            self.autoContinuePending = false
            self.deferredCompletePending = false
            self.deferredFinishPending = false
            self.offloadSessionStartedAt = nil
            self.autoContinueWorkItem?.cancel()
            self.autoContinueWorkItem = nil
            self.ackRetryWorkItem?.cancel()
            self.ackRetryWorkItem = nil
            self.lastAckEndData = nil
            self.setOffloadingHistory(false)
            var tDiff = BleStateDiff()
            tDiff.updateOffloadThroughput = true
            tDiff.offloadPagesPerSecond = nil
            tDiff.offloadEstimatedSecondsRemaining = nil
            self.pushDiff(tDiff)
            // Ask the strap to exit any stuck historical TX non-destructively (unacked chunks stay safe in flash)
            if self.peripheral != nil, self.commandCharacteristic != nil {
                self.sendCommandOnQueue(.abortHistoricalTransmits, payload: [0x00], withResponse: false)
            }
            // Re-arm realtime HR immediately so live HR never stays permanently dead after a stalled offload!
            self.armRealtimeHrIfIdle()
            self.emit(.log("Descarga histórica en pausa (sin respuesta de la pulsera tras 14s)"))
            self.emit(.historicalStalled)
        }
        offloadStallWatchdogWorkItem = item
        bleQueue.asyncAfter(deadline: .now() + 14.0, execute: item)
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
        ackRetryWorkItem?.cancel()
        ackRetryWorkItem = nil
        handshakeRetryWorkItem?.cancel()
        handshakeRetryWorkItem = nil
        failReconnectWorkItem?.cancel()
        failReconnectWorkItem = nil
        rapidReconnectWorkItem?.cancel()
        rapidReconnectWorkItem = nil
        stableLinkWorkItem?.cancel()
        stableLinkWorkItem = nil
        autoContinueWorkItem?.cancel()
        autoContinueWorkItem = nil
        liveHrStaleWorkItem?.cancel()
        liveHrStaleWorkItem = nil
        extendedBatteryTimeoutWorkItem?.cancel()
        extendedBatteryTimeoutWorkItem = nil
        rebootWatchdogWorkItem?.cancel()
        rebootWatchdogWorkItem = nil
        periodicBackfillTimer?.cancel()
        periodicBackfillTimer = nil
    }

    private func resetTransientLinkState(clearPeripheral: Bool) {
        offloadLinkGen &+= 1
        flushWatermarkDefaultsIfNeeded()
        cancelAllTimers()
        commandQueue.removeAll()
        updateQueuedCountSnapshot()
        isWriteInFlight = false
        reassemblers.removeAll()
        deferredPostBondReadCharacteristics.removeAll()
        if clearPeripheral {
            peripheral?.delegate = nil
            peripheral = nil
        }
        commandCharacteristic = nil
        bondProbeSent = false
        bondRetryCount = 0
        connectHandshakeDone = false
        gattTreeLoggedThisLink = false
        gotClockReplyThisLink = false
        gotDataRangeReplyThisLink = false
        autoOffloadDispatchedThisLink = false
        clockCorrectionAttemptedThisLink = false
        linkUpSince = nil
        bondedAt = nil
        realtimeArmedAt = nil
        offloadChunksAckedCount = 0
        offloadChunksInBatchCount = 0
        offloadFramesCount = 0
        offloadBatchIndexValue = 1
        offloadSessionStartBacklogPages = nil
        offloadSessionStartReadPage = nil
        offloadSessionStartedAt = nil
        lastOffloadUiPushAt = 0
        lastPersistedWatermarkChunkCount = 0
        offloadFirstChunkUnix = nil
        offloadCurrentChunkUnix = nil
        lastReportedOffloadProgress = nil
        autoContinuePending = false
        deferredCompletePending = false
        deferredFinishPending = false
        inFlightChunkPersistCount = 0
        inFlightChunkDecodeCount = 0
        sentR10R11QuiesceThisLink = false
        lastAckEndData = nil
        ackRetryCountForCurrentChunk = 0
        preferConfirmedAckThisLink = false
        pagesBeforeAutoContinueProbe = nil
        deferredInfoCommandsPending = false
        liveImuStreamingEnabled = false
        liveOpticalStreamingEnabled = false
        cancelPendingHapticSequenceOnQueue()
        clearPublishedHrOnQueue(resetSanitizer: true)
        var imuDiff = BleStateDiff()
        imuDiff.isLiveImuStreaming = false
        imuDiff.isLiveOpticalStreaming = false
        pushDiff(imuDiff)
        pendingRawHistoryFrames.removeAll()
        disModel = nil
        disSerial = nil
        disHardwareRev = nil
        sessionDeviceClockRef = nil
        sessionWallClockRef = nil
        sessionOldestUnix = nil
        sessionNewestUnix = nil
        strapClockDriftSeconds = nil
        lastKnownBacklogPages = nil
        lastHardwareRangeBacklogPages = nil
        lastBatchTrimAdvanced = false
        sessionRingWritePage = nil
        sessionRingReadPage = nil
        sessionRingCapacity = nil
        currentSessionLastTrim = nil
        lastSessionCompletedTrim = nil
        autoContinueCountThisLink = 0

        var diff = BleStateDiff()
        if isOffloadingHistory {
            isOffloadingHistory = false
            diff.isOffloadingHistory = false
        }
        diff.updateBacklogPagesBehind = true
        diff.backlogPagesBehind = nil
        diff.updateStrapClockDriftSeconds = true
        diff.strapClockDriftSeconds = nil
        diff.offloadChunksAcked = 0
        diff.offloadFramesThisSession = 0
        diff.offloadBatchIndex = 1
        diff.updateOffloadProgress = true
        diff.offloadProgress = nil
        diff.updateOffloadCurrentChunkUnix = true
        diff.offloadCurrentChunkUnix = nil
        diff.updateOffloadSessionStartBacklogPages = true
        diff.offloadSessionStartBacklogPages = nil
        diff.updateOffloadThroughput = true
        diff.offloadPagesPerSecond = nil
        diff.offloadEstimatedSecondsRemaining = nil
        diff.isCharging = false
        diff.updateBatteryPackPercent = true
        diff.batteryPackPercent = nil
        pushDiff(diff)
    }

    /// Updates durable offload watermarks in memory immediately and throttles `UserDefaults` XPC writes
    /// to every 10 chunks (+ explicit flush on complete/stall/abort/disconnect), removing per-chunk cfprefsd latency.
    private func recordDurableSyncedWatermark(unix: UInt32, trimCursor: UInt32, persistDefaultsNow: Bool = false) {
        let uInt = Int(unix)
        let maxPlausibleUnix = Int(Date().timeIntervalSince1970) + 86_400
        var changedUnix = false
        if uInt > 1_700_000_000 && uInt <= maxPlausibleUnix && uInt > (lastSyncedChunkUnixValue ?? 0) {
            lastSyncedChunkUnixValue = uInt
            watermarkDefaultsDirty = true
            changedUnix = true
        }
        if trimCursor != 0xFFFF_FFFF && trimCursor != lastSyncedTrimCursorValue {
            lastSyncedTrimCursorValue = trimCursor
            watermarkDefaultsDirty = true
        }
        if persistDefaultsNow {
            flushWatermarkDefaultsIfNeeded()
        }
        if changedUnix && persistDefaultsNow {
            var diff = BleStateDiff()
            diff.updateLastSyncedChunkUnix = true
            diff.lastSyncedChunkUnix = lastSyncedChunkUnixValue
            pushDiff(diff)
        }
    }

    private func flushWatermarkDefaultsIfNeeded() {
        guard watermarkDefaultsDirty else { return }
        watermarkDefaultsDirty = false
        lastPersistedWatermarkChunkCount = offloadChunksAckedCount
        if let uInt = lastSyncedChunkUnixValue {
            UserDefaults.standard.set(uInt, forKey: Self.lastSyncedChunkUnixKey)
            var diff = BleStateDiff()
            diff.updateLastSyncedChunkUnix = true
            diff.lastSyncedChunkUnix = uInt
            pushDiff(diff)
        }
        if let trim = lastSyncedTrimCursorValue, trim != 0xFFFF_FFFF {
            UserDefaults.standard.set(NSNumber(value: trim), forKey: Self.lastSyncedTrimCursorKey)
        }
    }

    private func nextSeq() -> UInt8 {
        let s = commandSeq
        commandSeq = commandSeq &+ 1
        if commandSeq == 0 { commandSeq = 1 }
        return s
    }

    private func handleHistoricalCompleteOnBleQueue() {
        offloadStallWatchdogWorkItem?.cancel()
        offloadStallWatchdogWorkItem = nil
        ackRetryWorkItem?.cancel()
        ackRetryWorkItem = nil
        lastAckEndData = nil
        deferredCompletePending = false
        pendingRawHistoryFrames.removeAll()
        if currentOffloadReceivedRecords {
            emptySyncStreak = 0
        } else if autoContinueCountThisLink == 0 {
            emptySyncStreak += 1
        }
        let trimAdvanced: Bool = {
            guard let cur = currentSessionLastTrim, cur != 0xFFFF_FFFF else { return false }
            return cur != lastSessionCompletedTrim
        }()
        lastBatchTrimAdvanced = trimAdvanced
        if let cur = currentSessionLastTrim, cur != 0xFFFF_FFFF {
            lastSessionCompletedTrim = cur
        }
        // Fast batch continuation: when a deep backlog is actively draining (> 64 pages left & trim advanced),
        // launch the next `SEND_HISTORICAL_DATA` burst immediately without an extra `GET_DATA_RANGE` round-trip,
        // recalibrating with `GET_DATA_RANGE` every 5th batch and near the tail (<= 64 pages)!
        if WhoopOffloadProgressCalculator.shouldFastContinueWithoutRangeProbe(
            receivedRecords: currentOffloadReceivedRecords,
            trimAdvanced: trimAdvanced,
            chunksInBatch: offloadChunksInBatchCount,
            batchIndex: autoContinueCountThisLink,
            remainingPagesEstimate: lastKnownBacklogPages,
            probeEveryNBatches: 5,
            maxBatchesPerSession: 1000,
            liveImuStreaming: liveImuStreamingEnabled,
            isReady: connectionState == .ready
        ) {
            autoContinueCountThisLink += 1
            offloadBatchIndexValue = autoContinueCountThisLink + 1
            var bDiff = BleStateDiff()
            bDiff.offloadBatchIndex = offloadBatchIndexValue
            pushDiff(bDiff)
            autoContinuePending = true
            emit(.log("Continuando descarga rápida WHOOP (tanda \(offloadBatchIndexValue), ~\(lastKnownBacklogPages ?? 0) págs. restantes)…"))
            startHistoricalOffloadNow()
            return
        }
        let shouldProbe = WhoopOffloadProgressCalculator.shouldQueryMoreAfterComplete(
            receivedRecords: currentOffloadReceivedRecords,
            trimAdvanced: trimAdvanced,
            chunksInBatch: offloadChunksInBatchCount,
            batchIndex: autoContinueCountThisLink,
            maxBatchesPerSession: 1000,
            liveImuStreaming: liveImuStreamingEnabled,
            isReady: connectionState == .ready
        )
        if shouldProbe {
            probeFreshDataRangeAfterComplete()
        } else {
            requestCleanFinishWhenDecodesDrain()
        }
    }

    private func handleCompleteFrame(_ raw: [UInt8]) {
        if liveImuStreamingEnabled {
            if verifyFrame(raw, family: activeFamily).ok,
               let imuBatch = WhoopRawImuDecoder.decode(rawFrame: raw, family: activeFamily) {
                if let hr = imuBatch.hrBpm {
                    publishThrottledHr(hr, rrMs: imuBatch.rrMs)
                }
                emit(.rawImu(batch: imuBatch, timestamp: Date()))
                return
            }
            if activeFamily == .whoop4, raw.count >= 6, raw[4] == 43 || raw[4] == 51 {
                let declLen = Int(raw[1]) | (Int(raw[2]) << 8)
                emit(.log("IMU raw type=\(raw[4]) bytes=\(raw.count) dataLen=\(declLen - 7) (esperado 1917)"))
            }
        }
        if liveOpticalStreamingEnabled,
           activeFamily == .whoop4,
           verifyFrame(raw, family: .whoop4).ok,
           let opticalBatch = Whoop4RawOptical.decode(raw) {
            emit(.rawOptical(batch: opticalBatch, timestamp: Date()))
            return
        }

        // Orphaned raw-IMU fail-safe (matches upstream #2846 / commit 5fabbed):
        // If raw realtime IMU packets (type 43 or 51) keep arriving while no VBT/optical session is active
        // (e.g. after an app crash mid-set), automatically send STOP_RAW_DATA + TOGGLE_IMU_MODE off with a
        // 30s cooldown to protect strap battery — while strictly exempting live WHOOP MG R17 ECG frames!
        if !isOffloadingHistory && !liveImuStreamingEnabled && !liveOpticalStreamingEnabled {
            let nowWall = Date().timeIntervalSince1970
            let pktType: UInt8?
            switch activeFamily {
            case .whoop5: pktType = raw.count > 8 ? raw[8] : nil
            case .whoop4: pktType = raw.count > 4 ? raw[4] : nil
            }
            if let pktType, (pktType == 43 || pktType == 51),
               nowWall - lastLiveImuStoppedAt >= 3.0,
               nowWall - lastUnexpectedImuStopAt >= 30.0,
               (activeFamily != .whoop5 || Whoop5Ecg.r17FromFrame(raw) == nil) {
                lastUnexpectedImuStopAt = nowWall
                switch activeFamily {
                case .whoop5:
                    sendCommandOnQueue(.stopRawData, payload: [0x01], withResponse: true)
                    sendCommandOnQueue(.toggleIMUMode, payload: [0x01, 0x00], withResponse: true)
                case .whoop4:
                    sendCommandOnQueue(.sendR10R11Realtime, payload: [0x00], withResponse: true)
                    sendCommandOnQueue(.toggleIMUMode, payload: [0x01, 0x00], withResponse: true)
                    sendCommandOnQueue(.stopRawData, payload: [0x01], withResponse: true)
                }
                emit(.log("⚠️ Fail-safe IMU: detenido flujo crudo huérfano (tipo \(pktType)) para ahorrar batería"))
                return
            }
        }

        let nowUnix = Int(Date().timeIntervalSince1970)

        // ZERO-PARSE HOT PATH on `bleQueue`: during active historical offload, peek the 1-byte packet type via
        // `frameTypeName` (< 1 µs, zero CRC32, zero dictionary allocation) and buffer raw HISTORICAL_DATA bytes
        // so CoreBluetooth's delegate queue stays 100% unblocked and decoding+SQLite WAL persist run on `chunkPersistQueue`!
        if isOffloadingHistory, let fastType = frameTypeName(raw, family: activeFamily) {
            if fastType == "HISTORICAL_DATA" {
                ackRetryWorkItem?.cancel()
                ackRetryWorkItem = nil
                lastAckEndData = nil
                ackRetryCountForCurrentChunk = 0
                pendingRawHistoryFrames.append(raw)
                offloadFramesCount += 1
                if pendingRawHistoryFrames.count == 1 || (pendingRawHistoryFrames.count & 31) == 0 {
                    armOffloadStallWatchdog()
                    pushCoalescedOffloadUiDiff(force: offloadFramesCount == 1)
                }
                return
            }
            if fastType == "EVENT" {
                // CRITICAL: Process live EVENT state changes (charging / battery pack / wrist-off) WITHOUT
                // cancelling `ackRetryWorkItem`, resetting `armOffloadStallWatchdog()`, or triggering backfill!
                let evParsed = parseFrame(raw, family: activeFamily)
                if evParsed.ok {
                    handleLiveEventPacket(raw: raw, parsed: evParsed, allowBackfillTrigger: false)
                }
                pendingRawHistoryFrames.append(raw)
                return
            }
            if fastType == "CONSOLE_LOGS" {
                return
            }
            if fastType == "REALTIME_DATA" || fastType == "REALTIME_RAW_DATA" {
                // Drop any stray in-flight realtime frames while historical offload is active (zero CPU/MainActor noise).
                return
            }
        }

        let parsed = parseFrame(raw, family: activeFamily)
        guard parsed.ok else { return }

        // Historical metadata state machine FIRST (HISTORY_START / HISTORY_END / HISTORY_COMPLETE)
        if parsed.typeName == "METADATA" {
            switch classifyHistoricalMeta(parsed) {
            case .start:
                ackRetryWorkItem?.cancel()
                ackRetryWorkItem = nil
                lastAckEndData = nil
                setOffloadingHistory(true)
                armOffloadStallWatchdog()
                pendingRawHistoryFrames.removeAll(keepingCapacity: true)
                return
            case .end(let unix, let trim):
                ackRetryWorkItem?.cancel()
                ackRetryWorkItem = nil
                lastAckEndData = nil
                armOffloadStallWatchdog()
                currentSessionLastTrim = trim
                offloadChunksInBatchCount += 1
                if offloadFirstChunkUnix == nil && unix > 0 {
                    offloadFirstChunkUnix = Int(unix)
                }
                offloadCurrentChunkUnix = Int(unix)
                let rawChunk = pendingRawHistoryFrames
                pendingRawHistoryFrames.removeAll(keepingCapacity: true)
                if let liveRemPages = WhoopOffloadProgressCalculator.estimateRemainingPagesFromTrim(
                    trimCursor: trim,
                    writePage: sessionRingWritePage,
                    readPage: offloadSessionStartReadPage ?? sessionRingReadPage,
                    capacity: sessionRingCapacity,
                    startBacklogPages: offloadSessionStartBacklogPages
                ) {
                    lastKnownBacklogPages = liveRemPages
                }
                let ackStart = (activeFamily == .whoop5) ? 21 : 17
                let endData = raw.count >= ackStart + 8 ? Array(raw[ackStart..<(ackStart + 8)]) : []
                let alreadyStoredChunk = WhoopIncrementalSyncGate.isAlreadySavedChunk(
                    unix: unix,
                    trimCursor: trim,
                    lastSyncedChunkUnix: lastSyncedChunkUnixValue,
                    lastSyncedTrimCursor: lastSyncedTrimCursorValue,
                    ringCapacity: sessionRingCapacity
                )
                if rawChunk.isEmpty || alreadyStoredChunk {
                    if alreadyStoredChunk {
                        currentOffloadReceivedRecords = true
                    }
                    // Empty metadata-only or already-stored chunk: instant fast-ACK (< 0.05 ms) with zero decode/SQLite!
                    ackHistoricalChunkOnBleQueue(endData: endData)
                    if !alreadyStoredChunk {
                        emit(.historicalChunk(unix: unix, trimCursor: trim, endData: endData, streams: Streams(), persistedRowId: 0))
                    }
                    return
                }
                let fam = activeFamily
                let devClk = sessionDeviceClockRef ?? nowUnix
                let wallClk = sessionWallClockRef ?? nowUnix
                let oldestU = sessionOldestUnix
                let newestU = sessionNewestUnix
                let sessionGen = offloadLinkGen

                // FASTEST PIPELINED PATH (100% safe-trim!): persist compact binary raw frames ("WRF1", ~5 KB, < 0.2 ms)
                // directly to SQLite WAL on `chunkPersistQueue` -> IMMEDIATELY send `CMD 23` ACK on `bleQueue` so the strap
                // resumes BLE streaming with ~0.3 ms latency -> decode frames concurrently on `chunkDecodeQueue`!
                if let rawPersistHandler = immediateRawChunkPersistHandler {
                    let envelope = WhoopRawChunkEnvelope(
                        family: fam,
                        deviceClockRef: devClk,
                        wallClockRef: wallClk,
                        sessionOldestUnix: oldestU,
                        sessionNewestUnix: newestU,
                        rawFrames: rawChunk
                    )
                    inFlightChunkPersistCount += 1
                    inFlightChunkDecodeCount += 1
                    chunkPersistQueue.async { [weak self] in
                        let rowId = rawPersistHandler(envelope)
                        guard let self else { return }
                        if let rowId {
                            self.bleQueue.async { [weak self] in
                                guard let self, self.offloadLinkGen == sessionGen else { return }
                                self.inFlightChunkPersistCount = max(0, self.inFlightChunkPersistCount - 1)
                                self.currentOffloadReceivedRecords = true
                                self.ackHistoricalChunkOnBleQueue(endData: endData)
                                let persistNow = (self.offloadChunksAckedCount - self.lastPersistedWatermarkChunkCount) >= 10
                                self.recordDurableSyncedWatermark(unix: unix, trimCursor: trim, persistDefaultsNow: persistNow)
                                if self.deferredCompletePending && self.inFlightChunkPersistCount == 0 {
                                    self.handleHistoricalCompleteOnBleQueue()
                                }
                            }
                            self.chunkDecodeQueue.async { [weak self] in
                                let streams = extractHistoricalStreamsFast(
                                    rawFrames: envelope.rawFrames,
                                    deviceClockRef: envelope.deviceClockRef,
                                    wallClockRef: envelope.wallClockRef,
                                    family: envelope.family,
                                    sessionOldestUnix: envelope.sessionOldestUnix,
                                    sessionNewestUnix: envelope.sessionNewestUnix
                                )
                                guard let self else { return }
                                self.emit(.historicalChunk(unix: unix, trimCursor: trim, endData: endData, streams: streams, persistedRowId: rowId))
                                self.bleQueue.async { [weak self] in
                                    guard let self, self.offloadLinkGen == sessionGen else { return }
                                    self.inFlightChunkDecodeCount = max(0, self.inFlightChunkDecodeCount - 1)
                                    if self.deferredFinishPending && self.inFlightChunkPersistCount == 0 && self.inFlightChunkDecodeCount == 0 {
                                        self.finishHistoricalOffloadCleanly()
                                    }
                                }
                            }
                        } else {
                            // SQLite WAL insert failed: NEVER ACK CMD 23 (safe-trim invariant!); hand off for fallback persist/error log.
                            self.chunkDecodeQueue.async { [weak self] in
                                let streams = extractHistoricalStreamsFast(
                                    rawFrames: envelope.rawFrames,
                                    deviceClockRef: envelope.deviceClockRef,
                                    wallClockRef: envelope.wallClockRef,
                                    family: envelope.family,
                                    sessionOldestUnix: envelope.sessionOldestUnix,
                                    sessionNewestUnix: envelope.sessionNewestUnix
                                )
                                guard let self else { return }
                                self.emit(.historicalChunk(unix: unix, trimCursor: trim, endData: endData, streams: streams, persistedRowId: nil))
                                self.bleQueue.async { [weak self] in
                                    guard let self, self.offloadLinkGen == sessionGen else { return }
                                    self.inFlightChunkPersistCount = max(0, self.inFlightChunkPersistCount - 1)
                                    self.inFlightChunkDecodeCount = max(0, self.inFlightChunkDecodeCount - 1)
                                    if self.deferredCompletePending && self.inFlightChunkPersistCount == 0 {
                                        self.handleHistoricalCompleteOnBleQueue()
                                    } else if self.deferredFinishPending && self.inFlightChunkPersistCount == 0 && self.inFlightChunkDecodeCount == 0 {
                                        self.finishHistoricalOffloadCleanly()
                                    }
                                }
                            }
                        }
                    }
                    return
                }

                // Legacy fallback path (when only decoded-Streams persist handler is registered)
                let persistHandler = immediateChunkPersistHandler
                inFlightChunkPersistCount += 1
                chunkPersistQueue.async { [weak self] in
                    let streams = extractHistoricalStreamsFast(
                        rawFrames: rawChunk,
                        deviceClockRef: devClk,
                        wallClockRef: wallClk,
                        family: fam,
                        sessionOldestUnix: oldestU,
                        sessionNewestUnix: newestU
                    )
                    let hasAnySamples = !streams.hr.isEmpty || !streams.rr.isEmpty || !streams.skinTemp.isEmpty
                        || !streams.gravity.isEmpty || !streams.steps.isEmpty || !streams.ppgHr.isEmpty
                        || !streams.skinContact.isEmpty || !streams.ambientLight.isEmpty
                        || !streams.signalQuality.isEmpty || !streams.events.isEmpty
                    guard let self else { return }
                    if !hasAnySamples {
                        self.bleQueue.async { [weak self] in
                            guard let self, self.offloadLinkGen == sessionGen else { return }
                            self.inFlightChunkPersistCount = max(0, self.inFlightChunkPersistCount - 1)
                            self.ackHistoricalChunkOnBleQueue(endData: endData)
                            if self.deferredCompletePending && self.inFlightChunkPersistCount == 0 {
                                self.handleHistoricalCompleteOnBleQueue()
                            }
                        }
                        self.emit(.historicalChunk(unix: unix, trimCursor: trim, endData: endData, streams: streams, persistedRowId: 0))
                    } else if let persistHandler {
                        let rowId = persistHandler(streams, fam)
                        if let rowId {
                            self.bleQueue.async { [weak self] in
                                guard let self, self.offloadLinkGen == sessionGen else { return }
                                self.inFlightChunkPersistCount = max(0, self.inFlightChunkPersistCount - 1)
                                self.currentOffloadReceivedRecords = true
                                self.ackHistoricalChunkOnBleQueue(endData: endData)
                                let persistNow = (self.offloadChunksAckedCount - self.lastPersistedWatermarkChunkCount) >= 10
                                self.recordDurableSyncedWatermark(unix: unix, trimCursor: trim, persistDefaultsNow: persistNow)
                                if self.deferredCompletePending && self.inFlightChunkPersistCount == 0 {
                                    self.handleHistoricalCompleteOnBleQueue()
                                }
                            }
                            self.emit(.historicalChunk(unix: unix, trimCursor: trim, endData: endData, streams: streams, persistedRowId: rowId))
                        } else {
                            self.bleQueue.async { [weak self] in
                                guard let self, self.offloadLinkGen == sessionGen else { return }
                                self.inFlightChunkPersistCount = max(0, self.inFlightChunkPersistCount - 1)
                                if self.deferredCompletePending && self.inFlightChunkPersistCount == 0 {
                                    self.handleHistoricalCompleteOnBleQueue()
                                }
                            }
                            self.emit(.historicalChunk(unix: unix, trimCursor: trim, endData: endData, streams: streams, persistedRowId: nil))
                        }
                    } else {
                        self.bleQueue.async { [weak self] in
                            guard let self, self.offloadLinkGen == sessionGen else { return }
                            self.inFlightChunkPersistCount = max(0, self.inFlightChunkPersistCount - 1)
                            self.currentOffloadReceivedRecords = true
                            self.recordDurableSyncedWatermark(unix: unix, trimCursor: trim, persistDefaultsNow: true)
                            if self.deferredCompletePending && self.inFlightChunkPersistCount == 0 {
                                self.handleHistoricalCompleteOnBleQueue()
                            }
                        }
                        self.emit(.historicalChunk(unix: unix, trimCursor: trim, endData: endData, streams: streams, persistedRowId: nil))
                    }
                }
                return
            case .complete:
                if inFlightChunkPersistCount > 0 {
                    deferredCompletePending = true
                    return
                }
                handleHistoricalCompleteOnBleQueue()
                return
            case .other:
                break
            }
        }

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
                if abs(drift) > 120 && !clockCorrectionAttemptedThisLink {
                    sendSetClockNow(reasonDrift: drift)
                    if abs(drift) > 86_400 {
                        // Wait for post-SET_CLOCK GET_CLOCK readback before unlocking historical offload
                        pushDiff(diff)
                        return
                    }
                }
                gotClockReplyThisLink = true
                triggerGatedHistoricalOffloadIfReady()
            }
            if let fw = parsed.parsed["fw_harvard"]?.stringValue ?? parsed.parsed["fw_version"]?.stringValue {
                if let fwKey = FirmwareAttribution.prefKey(peripheralId: lastKnownStrapUUID) {
                    UserDefaults.standard.set(fw, forKey: fwKey)
                }
                let resolvedFw = FirmwareAttribution.resolve(
                    live: fw,
                    perDevice: nil,
                    legacyGlobal: nil,
                    pairedCount: 1
                ) ?? fw
                diff.updateFirmwareVersion = true
                diff.firmwareVersion = resolvedFw
                hasDiff = true
            }
            let cmdOff = (activeFamily == .whoop5) ? 10 : 6
            if raw.count > cmdOff, raw[cmdOff] == WhoopCommand.getBodyLocationAndStatus.rawValue {
                let locReading = WhoopBodyLocationReading.decode(
                    frame: raw,
                    family: activeFamily,
                    prevPayloadHex: lastBodyLocationPayloadHex,
                    timestamp: Date()
                )
                if let hex = locReading.payloadHex {
                    lastBodyLocationPayloadHex = hex
                }
                diff.updateLatestBodyLocation = true
                diff.latestBodyLocation = locReading
                hasDiff = true
                emit(.bodyLocation(locReading))
                emit(.log("Ubicación WHOOP (cmd 84): \(locReading.spanishLabel)\(locReading.confidenceRaw.map { " (conf \($0))" } ?? "")"))
            } else if raw.count > cmdOff, raw[cmdOff] == WhoopCommand.getAlarmTime.rawValue {
                let outcome = WhoopAlarmReadback.decode(frame: raw, family: activeFamily)
                diff.updateVerifiedAlarm = true
                switch outcome {
                case .armed(let ep):
                    let hhmm = WhoopAlarmReadback.formatLocalTime(epoch: ep)
                    let matches = WhoopAlarmReadback.matchesTarget(readbackEpoch: ep, targetEpoch: lastArmedAlarmTargetEpoch)
                    diff.verifiedAlarmEpochSec = Int(ep)
                    diff.alarmReadbackStatusText = matches
                        ? "✓ Alarma verificada en pulsera (\(hhmm))"
                        : "Alarma en pulsera: \(hhmm) (hora distinta)"
                    emit(.log(matches ? "✓ Alarma verificada en firmware WHOOP (\(hhmm))" : "⚠️ Alarma en firmware WHOOP lee \(hhmm)"))
                case .cleared:
                    diff.verifiedAlarmEpochSec = nil
                    diff.alarmReadbackStatusText = "Sin alarma armada en pulsera"
                    emit(.log("Lectura alarma WHOOP (cmd 67): ninguna alarma guardada"))
                case .unparsed(let hex):
                    diff.verifiedAlarmEpochSec = nil
                    diff.alarmReadbackStatusText = hex.isEmpty ? "Respuesta alarma vacía (cmd 67)" : "Respuesta alarma cruda: \(hex.prefix(24))"
                    emit(.log("Lectura alarma WHOOP (cmd 67): formato no estándar (\(hex.prefix(32)))"))
                }
                hasDiff = true
                emit(.alarmReadback(outcome, targetEpochSec: lastArmedAlarmTargetEpoch, timestamp: Date()))
            } else if raw.count > cmdOff, raw[cmdOff] == WhoopCommand.getExtendedBatteryInfo.rawValue {
                extendedBatteryTimeoutWorkItem?.cancel()
                extendedBatteryTimeoutWorkItem = nil
                let prevHex = UserDefaults.standard.string(forKey: Self.extendedBatteryPrevPayloadKey)
                let isW5 = (activeFamily == .whoop5)
                let (reportText, payHex) = ExtendedBatteryProbe.format(
                    frame: raw,
                    cmdOff: cmdOff,
                    isWhoop5: isW5,
                    prevPayloadHex: prevHex
                )
                if let payHex {
                    UserDefaults.standard.set(payHex, forKey: Self.extendedBatteryPrevPayloadKey)
                }
                let payStart = cmdOff + 1
                let payEnd = raw.count - 4
                var voltageV: Double? = nil
                if !isW5, payEnd - payStart >= 9 {
                    let mv = Int(raw[payStart + 7]) | (Int(raw[payStart + 8]) << 8)
                    if (2500...5000).contains(mv) {
                        voltageV = Double(mv) / 1000.0
                    }
                }
                diff.updateExtendedBattery = true
                diff.extendedBatteryVoltageV = voltageV
                diff.extendedBatteryReport = reportText
                hasDiff = true
                emit(.extendedBattery(voltageV: voltageV, report: reportText, timestamp: Date()))
                let voltTag = voltageV.map { String(format: "%.2f V", locale: Locale(identifier: "es_ES"), $0) } ?? "sin voltaje"
                emit(.log("✓ Batería extendida WHOOP (cmd 98): \(voltTag)"))
            } else if raw.count > cmdOff, raw[cmdOff] == WhoopCommand.getBatteryPackInfo.rawValue {
                extendedBatteryTimeoutWorkItem?.cancel()
                extendedBatteryTimeoutWorkItem = nil
                if let pack = BatteryPackInfo.decode(frame: raw, cmdOff: cmdOff) {
                    let report: String
                    if pack.displayable, let soc = pack.socPct {
                        let serPart = pack.serial.map { " · S/N \($0)" } ?? ""
                        report = String(format: "Pack WHOOP 5/MG conectado: %.1f%%%@", locale: Locale(identifier: "es_ES"), soc, serPart)
                    } else if !pack.present {
                        report = "Sin pack de batería acoplado (WHOOP 5/MG cmd 151)"
                    } else {
                        report = "Pack WHOOP 5/MG detectado (lectura sin % válido)"
                    }
                    diff.updateExtendedBattery = true
                    diff.extendedBatteryVoltageV = nil
                    diff.extendedBatteryReport = report
                    hasDiff = true
                    emit(.extendedBattery(voltageV: nil, report: report, timestamp: Date()))
                    emit(.log("✓ \(report)"))
                } else {
                    let report = "WHOOP 5/MG rechazó consulta manual de pack (cmd 151); el estado del pack se recibe por evento 109 al acoplarlo."
                    diff.updateExtendedBattery = true
                    diff.extendedBatteryVoltageV = nil
                    diff.extendedBatteryReport = report
                    hasDiff = true
                    emit(.extendedBattery(voltageV: nil, report: report, timestamp: Date()))
                    emit(.log("ℹ \(report)"))
                }
            } else if raw.count > cmdOff, raw[cmdOff] == WhoopCommand.setAdvertisingNameHarvard.rawValue {
                emit(.log("✓ Nombre BLE aceptado por WHOOP 4.0 · reconectando tras reinicio"))
            } else if raw.count > cmdOff, raw[cmdOff] == WhoopCommand.setAdvertisingName5.rawValue {
                emit(.log("✓ Nombre BLE actualizado en WHOOP 5/MG (cmd 140)"))
            }
            if DataRange.acceptsReply(raw, cmdOff: cmdOff, opcode: WhoopCommand.getDataRange.rawValue, verdictOK: parsed.ok),
               !DataRange.isPendingResponse(raw, cmdOff: cmdOff) {
                sessionOldestUnix = DataRange.oldestUnix(from: raw)
                sessionNewestUnix = DataRange.newestUnix(from: raw, wallNowUnix: nowUnix, futureSkewSeconds: 86_400)
                if let rp = DataRange.ringPointers(from: raw, cmdOff: cmdOff) {
                    sessionRingWritePage = rp.writePage
                    sessionRingReadPage = rp.readPage
                    sessionRingCapacity = rp.capacity
                    lastKnownBacklogPages = rp.pagesBehind
                    lastHardwareRangeBacklogPages = rp.pagesBehind
                    diff.updateBacklogPagesBehind = true
                    diff.backlogPagesBehind = rp.pagesBehind
                    if isOffloadingHistory && offloadSessionStartBacklogPages == nil && rp.pagesBehind > 0 {
                        offloadSessionStartBacklogPages = rp.pagesBehind
                        offloadSessionStartReadPage = rp.readPage
                        if offloadSessionStartedAt == nil {
                            offloadSessionStartedAt = Date().timeIntervalSince1970
                        }
                        diff.updateOffloadSessionStartBacklogPages = true
                        diff.offloadSessionStartBacklogPages = rp.pagesBehind
                    }
                    if isOffloadingHistory {
                        let nextProg = WhoopOffloadProgressCalculator.computeProgress(
                            oldestUnix: sessionOldestUnix,
                            firstChunkUnix: offloadFirstChunkUnix,
                            newestUnix: sessionNewestUnix,
                            wallNowUnix: nowUnix,
                            currentChunkUnix: offloadCurrentChunkUnix,
                            startBacklogPages: offloadSessionStartBacklogPages,
                            currentBacklogPages: lastKnownBacklogPages,
                            chunksAckedInSession: offloadChunksAckedCount,
                            framesInSession: offloadFramesCount,
                            previousProgress: lastReportedOffloadProgress
                        )
                        if lastReportedOffloadProgress.map({ nextProg - $0 >= 0.002 }) ?? true {
                            lastReportedOffloadProgress = nextProg
                            diff.updateOffloadProgress = true
                            diff.offloadProgress = nextProg
                        }
                    }
                    hasDiff = true
                }
                gotDataRangeReplyThisLink = true
                if !autoContinuePending {
                    evaluatePendingSyncAndStuckOnQueue(site: PendingSyncDiagnostic.siteConnect, persistedRows: nil)
                }
                if autoContinuePending {
                    autoContinueWorkItem?.cancel()
                    autoContinueWorkItem = nil
                    let freshPages = DataRange.pagesBehind(from: raw, cmdOff: cmdOff)
                    let prevPages = pagesBeforeAutoContinueProbe
                    pagesBeforeAutoContinueProbe = nil
                    let shouldLaunch = WhoopOffloadProgressCalculator.shouldLaunchFollowUpBatch(
                        freshBacklogPages: freshPages,
                        previousBatchBacklogPages: prevPages,
                        currentChunkUnix: offloadCurrentChunkUnix,
                        newestUnix: sessionNewestUnix,
                        trimAdvanced: lastBatchTrimAdvanced
                    )
                    if !shouldLaunch {
                        if hasDiff { pushDiff(diff) }
                        requestCleanFinishWhenDecodesDrain()
                        return
                    }
                    autoContinueCountThisLink += 1
                    offloadBatchIndexValue = autoContinueCountThisLink + 1
                    diff.offloadBatchIndex = offloadBatchIndexValue
                    if hasDiff { pushDiff(diff) }
                    emit(.log("Continuando descarga WHOOP (tanda \(offloadBatchIndexValue), ~\(freshPages ?? 0) págs. restantes)…"))
                    startHistoricalOffloadNow()
                    return
                }
                triggerGatedHistoricalOffloadIfReady()
            }
            if hasDiff { pushDiff(diff) }
        }

        // Live strap-originated EVENT packet
        if parsed.typeName == "EVENT" {
            handleLiveEventPacket(raw: raw, parsed: parsed, allowBackfillTrigger: true)
        }

        var sanitizedStreams = extractStreams(
            [parsed],
            deviceClockRef: sessionDeviceClockRef ?? nowUnix,
            wallClockRef: sessionWallClockRef ?? nowUnix,
            family: activeFamily
        )
        if let lastHR = sanitizedStreams.hr.last {
            if let cleanBpm = publishThrottledHr(lastHR.bpm, rrMs: sanitizedStreams.rr.map(\.rrMs)) {
                sanitizedStreams.hr = [HRSample(ts: lastHR.ts, bpm: cleanBpm)]
            } else {
                sanitizedStreams.hr = []
            }
        }
        if sanitizedStreams.events.contains(where: { $0.kind.hasPrefix("WRIST_OFF") }) {
            clearPublishedHrOnQueue(resetSanitizer: true)
        }
        if let batt = sanitizedStreams.battery.last, let soc = batt.soc {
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
        if !sanitizedStreams.hr.isEmpty || !sanitizedStreams.rr.isEmpty || !sanitizedStreams.skinTemp.isEmpty || !sanitizedStreams.battery.isEmpty || !sanitizedStreams.events.isEmpty {
            emit(.liveFrame(frame: parsed, streams: sanitizedStreams))
        }
    }

    private func handleLiveEventPacket(raw: [UInt8], parsed: ParsedFrame, allowBackfillTrigger: Bool) {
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
        } else if evKind.hasPrefix("WRIST_OFF") {
            clearPublishedHrOnQueue(resetSanitizer: true)
        } else if activeFamily == .whoop5,
                  (evKind.contains("(\(BatteryPackInfo.packInfoEvent))")
                    || (raw.count > 10 && Int(raw[10]) == BatteryPackInfo.packInfoEvent)),
                  let pack = BatteryPackInfo.decodeEventFrame(raw) {
            let packPct = pack.displayable ? pack.socPct.map { Int($0.rounded()) } : nil
            var diff = BleStateDiff()
            diff.isCharging = pack.present
            diff.updateBatteryPackPercent = true
            diff.batteryPackPercent = packPct
            pushDiff(diff)
            emit(.chargingState(isCharging: pack.present, packPercent: packPct, timestamp: Date()))
        }
        if allowBackfillTrigger {
            triggerBackfillOnQueue(trigger: .strap)
        }
    }

    private func clearPublishedHrOnQueue(resetSanitizer: Bool) {
        liveHrStaleWorkItem?.cancel()
        liveHrStaleWorkItem = nil
        if resetSanitizer {
            liveHrSanitizer.reset()
        }
        guard lastPublishedHrBpm != nil else { return }
        lastPublishedHrBpm = nil
        lastPublishedHrAt = 0
        var diff = BleStateDiff()
        diff.updateLatestHeartRate = true
        diff.latestHeartRate = nil
        pushDiff(diff)
    }

    @discardableResult
    private func publishThrottledHr(_ rawBpm: Int, rrMs: [Int] = [], skinContactLost: Bool = false) -> Int? {
        let now = Date().timeIntervalSince1970
        guard let bpm = liveHrSanitizer.ingest(rawBpm: rawBpm, rrMs: rrMs, skinContactLost: skinContactLost, now: now) else {
            clearPublishedHrOnQueue(resetSanitizer: skinContactLost)
            return nil
        }

        // Arm/reset 20s staleness watchdog so displayed HR NEVER freezes on an old workout value!
        liveHrStaleWorkItem?.cancel()
        let staleWork = DispatchWorkItem { [weak self] in
            self?.clearPublishedHrOnQueue(resetSanitizer: true)
        }
        liveHrStaleWorkItem = staleWork
        bleQueue.asyncAfter(deadline: .now() + WhoopLiveHrSanitizer.staleTimeoutSeconds, execute: staleWork)

        guard bpm != lastPublishedHrBpm || (now - lastPublishedHrAt) >= 1.5 else { return bpm }
        lastPublishedHrBpm = bpm
        lastPublishedHrAt = now
        var diff = BleStateDiff()
        diff.updateLatestHeartRate = true
        diff.latestHeartRate = bpm
        pushDiff(diff)
        return bpm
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
                let resub = pendingRestoredForceResubscribe
                pendingRestoredConnectedPeripheral = nil
                pendingRestoredForceResubscribe = false
                attachAlreadyConnectedPeripheral(restoredConnected, forceResubscribe: resub)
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
            if autoReconnectEnabled && !userRequestedDisconnect && !rapidReconnectPaused && lastKnownStrapUUID != nil {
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
        self.reassemblers.removeAll()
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
                attachAlreadyConnectedPeripheral(p, forceResubscribe: true)
            } else {
                pendingRestoredConnectedPeripheral = p
                pendingRestoredForceResubscribe = true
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
        // Each link must re-prove its encrypted bond via confirmed-write ack (`Whoop4BondAck` / `ClientHelloOutcome`),
        // while preserving `didBond` across radio-off re-entry with no disconnect callback in between!
        encryptedBond = false
        helloOutstanding = false
        helloSentAtEpoch = nil
        bondProbeSent = false
        bondRetryCount = 0
        connectHandshakeDone = false
        gattTreeLoggedThisLink = false
        linkUpSince = Date().timeIntervalSince1970
        if rebootPendingAt != nil {
            rebootPendingAt = nil
            rebootWatchdogWorkItem?.cancel()
            rebootWatchdogWorkItem = nil
            emit(.log("✓ WHOOP reconectada correctamente tras reinicio remoto"))
        }
        setConnectionState(.discovering)

        var diff = BleStateDiff()
        diff.encryptedBondVerified = false
        diff.helloSuppressedForStrap = HelloSuppressionStore.suppressed(idStr)
        diff.updateLastKnownStrapUUID = true
        diff.lastKnownStrapUUID = idStr
        diff.updateStrapName = true
        diff.strapName = strapName
        diff.autoReconnectEnabled = true
        diff.rapidReconnectPaused = false
        pushDiff(diff)

        peripheral.discoverServices(Self.allDiscoverServices)
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        let errDesc = WhoopConnectionDiagnostics.describeError(error)
        let wasPeerRemoved = WhoopConnectionDiagnostics.isPeerRemovedPairingError(error)
        resetTransientLinkState(clearPeripheral: false)
        emit(.log("Fallo al conectar WHOOP (\(errDesc))"))

        var errDiff = BleStateDiff()
        errDiff.updateLastDisconnectReason = true
        errDiff.lastDisconnectReasonText = errDesc
        if wasPeerRemoved {
            rapidReconnectPaused = true
            errDiff.rapidReconnectPaused = true
            errDiff.updatePairingGuideHint = true
            errDiff.pairingGuideHint = WhoopPostBondLoopDetector.recoveryGuideText()
        }
        pushDiff(errDiff)

        if wasPeerRemoved {
            setConnectionState(.disconnected)
            emit(.log("⚠ Emparejamiento rechazado por la WHOOP: sigue la guía para olvidar y re-emparejar"))
            return
        }

        guard autoReconnectEnabled, !userRequestedDisconnect, !rapidReconnectPaused, central.state == .poweredOn else {
            setConnectionState(.disconnected)
            return
        }

        failToConnectAttempts += 1
        let delaySec: Double = min(Double(failToConnectAttempts) * 4.0, 24.0)
        setConnectionState(.connecting)
        let target = peripheral
        failReconnectWorkItem?.cancel()
        let retry = DispatchWorkItem { [weak self] in
            guard let self, self.autoReconnectEnabled, !self.userRequestedDisconnect, !self.rapidReconnectPaused else { return }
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
        let now = Date().timeIntervalSince1970
        let errDesc = WhoopConnectionDiagnostics.describeError(error)
        let upSeconds = linkUpSince.map { max(0.0, now - $0) }
        let sinceBond = bondedAt.map { max(0.0, now - $0) }
        let sinceArm = realtimeArmedAt.map { max(0.0, now - $0) }
        let ackedChunks = offloadChunksAckedCount
        let wasOffloading = isOffloadingHistory
        let involuntaryDrop = !userRequestedDisconnect

        // Evaluate detectors BEFORE resetTransientLinkState clears per-link timestamps!
        let timedOut = involuntaryDrop && error != nil
        if marginalRadio.connectionEnded(wasArmed: realtimeArmedAt != nil, secondsSinceArm: sinceArm, timedOut: timedOut) {
            standardHRFallback = true
            emit(.log("Radio BLE ajustada (#80): pasando a FC estándar 0x2A37 para proteger descarga"))
        }

        let isTimeoutOrReset = WhoopConnectionDiagnostics.isTimeoutOrPairingError(error)
        let isPeerReset = WhoopConnectionDiagnostics.isPeerRemovedPairingError(error)
        let wasHelloUnacked = helloOutstanding
        let helloElapsedMs = helloSentAtEpoch.map { max(0, Int(((now - $0) * 1000.0).rounded())) } ?? 0
        var trippedHelloSuppression = false
        if countsAsBondRefusal(
            isAuthRefusalStatus: isPeerReset,
            helloUnacked: wasHelloUnacked,
            alreadyBonded: didBond,
            family: activeFamily
        ) {
            if wasHelloUnacked {
                emit(.log(ClientHelloOutcome.line(isHelloChar: false, charUuid: nil, elapsedMs: helloElapsedMs, status: nil)))
            }
            consecutiveHelloRefusals += 1
            let threshold = giveUpThresholdFor(authRefusal: isPeerReset, pauseThreshold: 5)
            if consecutiveHelloRefusals >= threshold && giveUpSuppressesHello(authRefusal: isPeerReset) {
                HelloSuppressionStore.setSuppressed(peripheral.identifier.uuidString, true)
                trippedHelloSuppression = true
            }
        }

        if rebootPendingAt != nil {
            rebootPendingAt = nil
            rebootWatchdogWorkItem?.cancel()
            rebootWatchdogWorkItem = nil
            emit(.log("✓ Pulsera WHOOP reiniciada (enlace cerrado tras cmd 29) · esperando reconexión…"))
        }

        let trippedBondLoop = isPeerReset || (!trippedHelloSuppression && postBondLoop.connectionEnded(
            wasBonded: bondedAt != nil,
            secondsSinceBond: sinceBond,
            isTimeoutOrPairingReset: involuntaryDrop && isTimeoutOrReset
        ))

        if involuntaryDrop && !systemIsReconnecting {
            if let up = upSeconds, up < 18.0 {
                rapidDropStreak += 1
            } else {
                rapidDropStreak = 0
            }
        }
        if wasOffloading {
            lastOffloadInterruptedByDisconnect = true
        }

        didBond = false
        encryptedBond = false
        helloOutstanding = false
        helloSentAtEpoch = nil
        isUserInitiatedConnect = false

        let shouldPersistReconnect = autoReconnectEnabled && !userRequestedDisconnect && central.state == .poweredOn && !trippedBondLoop
        resetTransientLinkState(clearPeripheral: !shouldPersistReconnect)

        let upStr = upSeconds.map { String(format: "%.1fs", $0) } ?? "0s"
        let chunkSuffix = wasOffloading ? " · \(ackedChunks) bloques guardados" : ""
        let reasonSummary = "\(errDesc) (enlace \(upStr)\(chunkSuffix))"

        var statusDiff = BleStateDiff()
        statusDiff.encryptedBondVerified = false
        statusDiff.updateLastDisconnectReason = true
        statusDiff.lastDisconnectReasonText = reasonSummary
        if trippedHelloSuppression {
            statusDiff.helloSuppressedForStrap = true
            statusDiff.updatePairingGuideHint = true
            statusDiff.pairingGuideHint = "WHOOP 5/MG no respondió a CLIENT_HELLO (\(consecutiveHelloRefusals) intentos): handshake silenciado para mantener FC en directo estable."
        }
        if trippedBondLoop {
            rapidReconnectPaused = true
            statusDiff.rapidReconnectPaused = true
            statusDiff.updatePairingGuideHint = true
            statusDiff.pairingGuideHint = WhoopPostBondLoopDetector.recoveryGuideText()
        }
        pushDiff(statusDiff)

        if trippedBondLoop {
            setConnectionState(.disconnected)
            emit(.log("⚠ Bucle de desconexión rápida detectado (\(reasonSummary)): reconexión pausada; sigue la guía de re-emparejamiento"))
            return
        }

        if shouldPersistReconnect {
            // Keep strong reference synchronously; if rapid drops occurred (< 18s), pace reconnect with backoff (5s/15s/30s)!
            self.peripheral = peripheral
            peripheral.delegate = self
            setConnectionState(.connecting)
            if systemIsReconnecting {
                emit(.log("Enlace WHOOP pausado (\(reasonSummary)) · iOS reconectando en segundo plano"))
            } else {
                let backoffSec = WhoopConnectionDiagnostics.reconnectBackoffSeconds(rapidDropStreak: rapidDropStreak)
                if backoffSec > 0.1 {
                    let target = peripheral
                    rapidReconnectWorkItem?.cancel()
                    let work = DispatchWorkItem { [weak self] in
                        guard let self, self.autoReconnectEnabled, !self.userRequestedDisconnect, !self.rapidReconnectPaused else { return }
                        guard let c = self.central, c.state == .poweredOn else { return }
                        self.peripheral = target
                        target.delegate = self
                        c.connect(target, options: Self.persistentConnectOptions())
                    }
                    rapidReconnectWorkItem = work
                    bleQueue.asyncAfter(deadline: .now() + backoffSec, execute: work)
                    emit(.log("WHOOP desconectada (\(reasonSummary)) · Reintentando en \(Int(backoffSec))s"))
                } else {
                    central.connect(peripheral, options: Self.persistentConnectOptions())
                    emit(.log("WHOOP desconectada (\(reasonSummary)) · Reconexión armada"))
                }
            }
        } else {
            setConnectionState(.disconnected)
            emit(.log("WHOOP desconectada (\(reasonSummary))"))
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
                if activeFamily == .whoop4 && c.uuid == WhoopBLEReader.batteryLevelUUID {
                    // WHOOP 4.0 0x2A19 is a constant 100% stub; ignore it to avoid battery flicker and pre-bond GATT chatter.
                    continue
                }
                peripheral.setNotifyValue(true, for: c)
            }

            if (activeFamily == .whoop5 && c.uuid == WhoopBLEReader.batteryLevelUUID)
                || c.uuid == WhoopBLEReader.disModelNumberUUID
                || c.uuid == WhoopBLEReader.disSerialNumberUUID
                || c.uuid == WhoopBLEReader.disHardwareRevisionUUID {
                if !deferredPostBondReadCharacteristics.contains(where: { $0.uuid == c.uuid }) {
                    deferredPostBondReadCharacteristics.append(c)
                }
            }
        }

        if commandCharacteristic != nil, !gattTreeLoggedThisLink, let svcs = peripheral.services {
            gattTreeLoggedThisLink = true
            let summary = svcs.map { svc in
                (svc.uuid.uuidString, (svc.characteristics ?? []).map { ($0.uuid.uuidString, $0.properties.rawValue) })
            }
            if let header = GattCapability.treeLines(summary).first {
                emit(.log("GATT \(activeFamily == .whoop5 ? "WHOOP 5/MG" : "WHOOP 4.0"): \(header)"))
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
        let cmdUUID = CBUUID(string: activeFamily.commandCharacteristicUUIDString)
        let isCmdChar = (characteristic.uuid == cmdUUID)

        if let errText = error?.localizedDescription {
            if activeFamily == .whoop5 && helloOutstanding {
                let elapsed = helloSentAtEpoch.map { max(0, Int(((Date().timeIntervalSince1970 - $0) * 1000.0).rounded())) } ?? 0
                emit(.log(ClientHelloOutcome.line(isHelloChar: isCmdChar, charUuid: characteristic.uuid.uuidString, elapsedMs: elapsed, status: errText)))
                helloOutstanding = false
                helloSentAtEpoch = nil
            }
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

        if isCmdChar {
            completeInFlightWrite()
        }

        let samePeripheral = (lastBondedPeripheralUUID == peripheral.identifier)
        switch activeFamily {
        case .whoop4:
            guard isCmdChar else { return }
            switch Whoop4BondAck.classify(
                didBond: didBond,
                encryptedBond: encryptedBond,
                samePeripheralAsBond: samePeripheral
            ) {
            case .firstBond:
                didBond = true
                encryptedBond = true
                lastBondedPeripheralUUID = peripheral.identifier
                consecutiveHelloRefusals = 0
                isUserInitiatedConnect = false
                var bDiff = BleStateDiff()
                bDiff.encryptedBondVerified = true
                pushDiff(bDiff)
                runPostBondHandshake()
            case .reprove:
                // CoreBluetooth re-entered didConnect without a disconnect (e.g. radio power cycle):
                // restore verified encrypted bond without resetting the bond-loop stopwatch!
                encryptedBond = true
                lastBondedPeripheralUUID = peripheral.identifier
                var bDiff = BleStateDiff()
                bDiff.encryptedBondVerified = true
                pushDiff(bDiff)
                emit(.log("✓ Enlace cifrado WHOOP 4.0 re-verificado tras reconexión"))
                if !connectHandshakeDone {
                    runPostBondHandshake()
                }
            case .alreadyProven:
                if !connectHandshakeDone {
                    runPostBondHandshake()
                }
            }
        case .whoop5:
            let wasHelloOutstanding = helloOutstanding
            let helloElapsedMs = helloSentAtEpoch.map { max(0, Int(((Date().timeIntervalSince1970 - $0) * 1000.0).rounded())) }
            if isCmdChar && wasHelloOutstanding {
                helloOutstanding = false
                helloSentAtEpoch = nil
            } else if !wasHelloOutstanding && !didBond {
                emit(.log(ClientHelloOutcome.declinedLine(charUuid: characteristic.uuid.uuidString, status: nil)))
            }
            switch ClientHelloOutcome.classify(
                isHelloChar: isCmdChar,
                helloOutstanding: wasHelloOutstanding,
                alreadyBonded: didBond,
                encryptedBond: encryptedBond,
                samePeripheralAsBond: samePeripheral,
                isWhoop5: true
            ) {
            case .firstBond:
                didBond = true
                encryptedBond = true
                lastBondedPeripheralUUID = peripheral.identifier
                consecutiveHelloRefusals = 0
                isUserInitiatedConnect = false
                HelloSuppressionStore.setSuppressed(peripheral.identifier.uuidString, false)
                var bDiff = BleStateDiff()
                bDiff.encryptedBondVerified = true
                bDiff.helloSuppressedForStrap = false
                pushDiff(bDiff)
                if let ms = helloElapsedMs, let warn = ClientHelloOutcome.unverifiedBondTimingLine(elapsedMs: ms) {
                    emit(.log(warn))
                }
                runPostBondHandshake()
            case .reprove:
                encryptedBond = true
                lastBondedPeripheralUUID = peripheral.identifier
                var bDiff = BleStateDiff()
                bDiff.encryptedBondVerified = true
                pushDiff(bDiff)
                emit(.log("✓ Enlace cifrado WHOOP 5/MG re-verificado tras reconexión"))
                if !connectHandshakeDone {
                    runPostBondHandshake()
                }
            case .alreadyProven, .notAnAck:
                break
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
                let contactLost = (parsed.contact == .supportedNotDetected)
                if contactLost {
                    clearPublishedHrOnQueue(resetSanitizer: true)
                    emit(.standardHeartRate(bpm: 0, rrMs: [], contact: parsed.contact, timestamp: Date()))
                    return
                }
                if let cleanBpm = publishThrottledHr(parsed.hr, rrMs: rrMs, skinContactLost: false) {
                    // During historical offload still refresh live UI HR (packet already arrived over BLE!)
                    // while skipping heavy downstream RR/cache ingestion until offload drains.
                    if !isOffloadingHistory {
                        emit(.standardHeartRate(bpm: cleanBpm, rrMs: rrMs, contact: parsed.contact, timestamp: Date()))
                    }
                }
            }
            return
        }

        if uuid == WhoopBLEReader.batteryLevelUUID, let pct = bytes.first {
            guard activeFamily != .whoop4 else { return }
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

        // Custom WHOOP service fragmented notification -> per-characteristic Reassembler -> parseFrame (100% off main thread!)
        // Isolating buffers by characteristic UUID prevents CMD/EVENT packets from interleaving into multi-fragment DATA frames!
        let charReassembler = reassemblers[uuid] ?? {
            let r = Reassembler(family: activeFamily)
            reassemblers[uuid] = r
            return r
        }()
        let completeFrames = charReassembler.feed(bytes)
        for frame in completeFrames {
            handleCompleteFrame(frame)
        }
    }
}
