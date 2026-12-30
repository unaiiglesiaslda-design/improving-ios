import Foundation
import CoreBluetooth
import Observation
import WhoopBLE
import WhoopProtocol

/// Connection lifecycle for an Amazfit Helio Strap (or standard BLE 0x180D heart-rate strap).
enum HelioConnectionState: String, Equatable, Sendable {
    case idle
    case scanning
    case connecting
    case connected
    case reconnecting
    case bluetoothOff
    case unauthorized

    var spanishLabel: String {
        switch self {
        case .idle: return "Sin conectar"
        case .scanning: return "Buscando…"
        case .connecting: return "Conectando…"
        case .connected: return "Conectada"
        case .reconnecting: return "Reconectando…"
        case .bluetoothOff: return "Bluetooth apagado"
        case .unauthorized: return "Sin permiso BLE"
        }
    }
}

/// Discovered BLE heart-rate peripheral shown in the Dispositivos picker.
struct HelioDiscoveredPeripheral: Identifiable, Equatable, Sendable {
    let id: UUID
    let name: String
    let rssi: Int
    let isLikelyHelio: Bool
    let isSystemConnected: Bool
}

/// Pure, unit-testable classification & sanitization helpers for Amazfit Helio Strap BLE GATT streams.
enum HelioStrapBleClassifier {

    /// Bluetooth SIG Company Identifier for Anhui Huami Information Technology Co., Ltd. (Amazfit / Zepp).
    static let huamiCompanyId: UInt16 = 0x0157

    /// Checks whether BLE Manufacturer Specific Data carries Huami / Amazfit / Zepp's SIG company ID (`0x0157`, LE `[0x57, 0x01]`).
    static func isHuamiManufacturerData(_ data: Data?) -> Bool {
        guard let data, data.count >= 2 else { return false }
        let companyId = UInt16(data[data.startIndex]) | (UInt16(data[data.startIndex + 1]) << 8)
        return companyId == huamiCompanyId
    }

    /// Identifies Amazfit Helio Strap (model A2445) and Zepp / Huami wearables from advertising, GATT UUIDs, manufacturer data, or DIS metadata.
    static func isLikelyHelioOrAmazfit(
        name: String?,
        manufacturerName: String? = nil,
        modelNumber: String? = nil,
        serviceUUIDs: [CBUUID] = [],
        manufacturerData: Data? = nil
    ) -> Bool {
        if isHuamiManufacturerData(manufacturerData) { return true }
        let upperUuids = Set(serviceUUIDs.map { $0.uuidString.uppercased() })
        if upperUuids.contains("FEE0") || upperUuids.contains("FEE1") { return true }

        let joined = [name, manufacturerName, modelNumber]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .joined(separator: " ")
        guard !joined.isEmpty else { return false }
        if joined.contains("whoop") { return false }
        let markers = ["helio", "amazfit", "zepp", "a2445", "huami"]
        return markers.contains { joined.contains($0) }
    }

    /// Determines whether a BLE peripheral discovered during an open scan should appear in the Helio Strap picker.
    /// Explicitly excludes WHOOP straps so dual-strap users never cross-bind by mistake, while surfacing:
    /// - The user's previously saved Helio Strap UUID (even if advertising without a local name)
    /// - Any Amazfit / Zepp / Huami device (`0xFEE0`, `0xFEE1`, SIG manufacturer `0x0157`, or name match)
    /// - Any standard BLE Heart Rate peripheral advertising `0x180D`
    static func shouldIncludeDiscoveredPeripheral(
        name: String?,
        serviceUUIDs: [CBUUID],
        manufacturerData: Data?,
        isSavedMatch: Bool
    ) -> Bool {
        let lowerName = (name ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lowerName.contains("whoop") { return false }
        if isSavedMatch { return true }
        if isLikelyHelioOrAmazfit(name: name, serviceUUIDs: serviceUUIDs, manufacturerData: manufacturerData) {
            return true
        }
        return serviceUUIDs.contains { $0.uuidString.uppercased() == "180D" }
    }

    /// Rejects non-contact or physiologically impossible heart rates while passing real hardware BPM untouched.
    static func sanitizeLiveHr(bpm: Int, contact: StandardHRContact) -> Int? {
        if contact == .supportedNotDetected { return nil }
        guard (28...235).contains(bpm) else { return nil }
        return bpm
    }

    /// Filters standard BLE 0x2A37 beat-to-beat R-R intervals (ms) to physiological cardiac bounds (300...2000 ms).
    static func filterValidRrIntervals(_ rrMs: [Int]) -> [Int] {
        rrMs.filter { (300...2000).contains($0) }
    }

    /// Extracts valid physiological R-R intervals (ms), preferring spec-compliant 1/1024s values
    /// and falling back to raw ticks only if a firmware emits direct milliseconds while standard decoding was empty.
    static func extractValidRrIntervals(rrStandardMs: [Int], rrRawTicks: [Int]) -> [Int] {
        let stdValid = filterValidRrIntervals(rrStandardMs)
        if !stdValid.isEmpty { return stdValid }
        return filterValidRrIntervals(rrRawTicks)
    }
}

/// High-frequency Amazfit Helio Strap BLE telemetry isolated from `ImprovingStore` so 1 Hz HR updates
/// NEVER trigger redraws of unrelated tabs, rings, or charts!
@MainActor
@Observable
final class HelioLiveTelemetryState {
    var liveHrBpm: Int? = nil
    var batteryPercent: Int? = nil
    var skinContactLost: Bool = false
    var connectionState: HelioConnectionState = .idle
    var deviceName: String = "Amazfit Helio Strap"
    var modelNumber: String? = nil
    var firmwareRevision: String? = nil
    var serialNumber: String? = nil
    var hardwareRevision: String? = nil
    var manufacturerName: String? = nil
    var discoveredDevices: [HelioDiscoveredPeripheral] = []
    var packetsReceived: Int = 0
    var rrPacketsReceived: Int = 0
    var lastLiveHrEpoch: Double? = nil
    var lastDisconnectReason: String? = nil
    var hrServiceMissing: Bool = false
    var isHrNotifying: Bool = false
    var supportsDirectBleAlert: Bool = false
    var hasAuthKey: Bool = HelioKeychainStore.hasAuthKey
    var authKeyMasked: String? = HelioKeychainStore.savedMaskedFingerprint
    var isChannelAuthenticated: Bool = false
    var isSyncingDirectHistory: Bool = false
    var directSyncStatusText: String? = nil
    var authErrorMessage: String? = nil
    var lastDirectSyncDate: Date? = nil
    var directBatteryCharging: Bool? = nil
    var directRealtimeSteps: Int? = nil
    var placementIsBicep: Bool = false
    var autoExportHealthKitEnabled: Bool = false
    var isExportingHealthKit: Bool = false
    var healthKitExportStatus: String? = nil
    var lastHealthKitExportDate: Date? = nil
    var nativeHealthSettings: HelioHealthSettingsSnapshot = HelioHealthSettingsSnapshot()
    var nativeAlarms: [HelioAlarm] = []
    var latestStrapReadiness: HelioStrapReadiness? = nil
    var latestPaiRecord: HelioPaiRecord? = nil
    var liveSleepStateAsleep: Bool? = nil
    var latestHealthAlert: HelioHealthAlert? = nil
    var sportSessionHrNormalAlert: Bool = false
    var bleLogs: [String] = [
        "Activa «Empuje de FC» (Heart Rate Push) en Zepp y pulsa Buscar para enlazar tu Amazfit Helio Strap."
    ]
}

/// Dedicated Bluetooth Low Energy reader for the **Amazfit Helio Strap (A2445)** (and compatible BLE Heart Rate straps):
/// - Multi-service discovery (`0x180D`, Huami/Zepp `0xFEE0` / `0xFEE1`, SIG manufacturer `0x0157`, and open foreground scan)
///   so iOS reliably detects Helio Strap even when already linked to Zepp or when `0x180D` is absent from primary ADV packets.
/// - Heart Rate Service (`0x180D`) → Heart Rate Measurement (`0x2A37`): live unfiltered BPM, sensor contact & R-R intervals.
/// - Battery Service (`0x180F`) → Battery Level (`0x2A19`): live battery percentage with periodic refresh.
/// - Device Information Service (`0x180A`): model number, firmware revision, hardware revision & manufacturer.
/// - Live GATT Service Changed (`didModifyServices`) support so enabling «Empuje de FC» in Zepp starts HR streaming automatically.
///
/// Runs on its own `CBCentralManager` (with state restoration) so WHOOP BLE and Helio Strap operate independently.
@MainActor
final class HelioStrapBLEReader: NSObject {

    static let shared = HelioStrapBLEReader(startCentralManager: true)

    nonisolated static let heartRateServiceUUID      = CBUUID(string: "180D")
    nonisolated static let heartRateMeasurementUUID  = CBUUID(string: "2A37")
    nonisolated static let huamiPrimaryServiceUUID   = CBUUID(string: "FEE0")
    nonisolated static let huamiSecondaryServiceUUID = CBUUID(string: "FEE1")
    nonisolated static let huamiControl0016UUID      = CBUUID(string: "00000016-0000-3512-2118-0009AF100700")
    nonisolated static let huamiData0017UUID         = CBUUID(string: "00000017-0000-3512-2118-0009AF100700")
    nonisolated static let huamiActivityData0005UUID = CBUUID(string: "00000005-0000-3512-2118-0009AF100700")
    nonisolated static let batteryServiceUUID        = CBUUID(string: "180F")
    nonisolated static let batteryLevelUUID          = CBUUID(string: "2A19")
    nonisolated static let immediateAlertServiceUUID = CBUUID(string: "1802")
    nonisolated static let alertLevelCharUUID        = CBUUID(string: "2A06")
    nonisolated static let deviceInfoServiceUUID     = CBUUID(string: "180A")
    nonisolated static let disModelNumberUUID        = CBUUID(string: "2A24")
    nonisolated static let disSerialNumberUUID       = CBUUID(string: "2A25")
    nonisolated static let disFirmwareRevUUID        = CBUUID(string: "2A26")
    nonisolated static let disHardwareRevUUID        = CBUUID(string: "2A27")
    /// Amazfit Helio Strap reports its Zepp OS firmware version in Software Revision (`0x2A28`) rather than `0x2A26`.
    nonisolated static let disSoftwareRevUUID        = CBUUID(string: "2A28")
    nonisolated static let disManufacturerUUID       = CBUUID(string: "2A29")

    nonisolated static let systemConnectedLookupServices: [CBUUID] = [
        heartRateServiceUUID,
        huamiPrimaryServiceUUID,
        huamiSecondaryServiceUUID
    ]

    private static let savedUuidKey = "improving_helio_saved_peripheral_uuid_v1"
    private static let savedNameKey = "improving_helio_saved_device_name_v1"
    private static let restoreIdentifier = "com.improving.helio.strap.central"

    private var centralManager: CBCentralManager?
    private var activePeripheral: CBPeripheral?
    private var pendingRestoredPeripheral: CBPeripheral?
    private var batteryCharacteristic: CBCharacteristic?
    private var immediateAlertCharacteristic: CBCharacteristic?
    private var huamiControl0016Char: CBCharacteristic?
    private var huamiData0017Char: CBCharacteristic?
    private var huamiActivityData0005Char: CBCharacteristic?
    private var channel0016Notifying: Bool = false
    private var channel0017Notifying: Bool = false
    private var channel0005Notifying: Bool = false
    private var standardHrNotifying: Bool = false
    private var channelSessionStarted: Bool = false
    private var authRejectedUntilKeyChange: Bool = false
    private let authSession = HelioAuthenticatedSession()
    private var peripheralsById: [UUID: CBPeripheral] = [:]
    private var discoveredNamesById: [UUID: String] = [:]
    private var reconnectTask: Task<Void, Never>?
    private var scanStopTask: Task<Void, Never>?
    private var connectTimeoutTask: Task<Void, Never>?
    private var staleHrWatchdogTask: Task<Void, Never>?
    private var batteryRefreshTask: Task<Void, Never>?
    private var reconnectAttempt: Int = 0
    private var userInitiatedDisconnect: Bool = false
    private var pendingAutoScan: Bool = false
    private var isAppInBackground: Bool = false
    private var lastHrReceivedAt: Date = .distantPast
    private var connectedAt: Date = .distantPast
    private var staleHrNotified: Bool = false
    private var noInitialHrHintLogged: Bool = false
    private var lastConnectionState: HelioConnectionState = .idle

    private(set) var savedPeripheralUUID: UUID?
    private(set) var savedDeviceName: String

    // Callbacks wired by `ImprovingStore`
    var onConnectionStateChanged: ((HelioConnectionState) -> Void)?
    var onDiscoveredDevicesChanged: (([HelioDiscoveredPeripheral]) -> Void)?
    var onLiveHeartRate: ((Int?, [Int], StandardHRContact, Date) -> Void)?
    var onBatteryPercent: ((Int) -> Void)?
    var onHardwareMetadata: ((String?, String?, String?, String?) -> Void)?
    var onHrServiceMissing: ((Bool) -> Void)?
    var onHrNotifyingChanged: ((Bool) -> Void)?
    var onImmediateAlertSupportChanged: ((Bool) -> Void)?
    var onChannelAuthStateChanged: ((Bool, String?) -> Void)?
    var onDirectSyncStateChanged: ((Bool, String?) -> Void)?
    var onDirectHistoryBundleReady: ((HelioDirectSyncBundle) -> Void)?
    var onDirectRealtimeSteps: ((HelioStepTotals) -> Void)?
    var onDirectBatteryChargingChanged: ((Bool?) -> Void)?
    var onHealthSettingsChanged: ((HelioHealthSettingsSnapshot) -> Void)?
    var onNativeAlarmsChanged: (([HelioAlarm]) -> Void)?
    var onSleepStateChanged: ((Bool) -> Void)?
    var onHealthAlert: ((HelioHealthAlert) -> Void)?
    var onStrapReadiness: (([HelioStrapReadiness]) -> Void)?
    var onPaiRecords: (([HelioPaiRecord]) -> Void)?
    var onSportSessionPush: ((HelioSportSessionCodec.Push) -> Void)?
    var userProfilePayloadProvider: (() -> [UInt8]?)?
    var savedCursorsProvider: (() -> [UInt8: Int64])?
    var onDisconnectReason: ((String?) -> Void)?
    var onLog: ((String) -> Void)?

    private var discoveredById: [UUID: HelioDiscoveredPeripheral] = [:]
    private var currentModelNumber: String?
    private var currentSerialNumber: String?
    private var currentFirmwareRev: String?
    private var currentSoftwareRev: String?
    private var currentHardwareRev: String?
    private var currentManufacturer: String?
    var onSerialNumber: ((String?) -> Void)?

    var isConnected: Bool {
        activePeripheral?.state == .connected
    }

    var hasSavedStrap: Bool {
        savedPeripheralUUID != nil
    }

    init(startCentralManager: Bool = true) {
        if let raw = UserDefaults.standard.string(forKey: Self.savedUuidKey),
           let parsed = UUID(uuidString: raw) {
            self.savedPeripheralUUID = parsed
        } else {
            self.savedPeripheralUUID = nil
        }
        let storedName = UserDefaults.standard.string(forKey: Self.savedNameKey)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.savedDeviceName = storedName.isEmpty ? "Amazfit Helio Strap" : storedName
        super.init()
        configureAuthSessionCallbacks()

        if startCentralManager {
            let options: [String: Any] = [
                CBCentralManagerOptionShowPowerAlertKey: false,
                CBCentralManagerOptionRestoreIdentifierKey: Self.restoreIdentifier
            ]
            self.centralManager = CBCentralManager(delegate: self, queue: .main, options: options)
        }
    }

    /// Synchronizes current CoreBluetooth state & restored peripheral state into newly bound callbacks
    /// (prevents cold-launch race if `CBCentralManager` transitioned before `bindHelioBle()` attached handlers).
    func syncCurrentStateToCallbacks() {
        guard let cm = centralManager else { return }
        switch cm.state {
        case .poweredOff:
            setConnectionState(.bluetoothOff)
        case .unauthorized:
            setConnectionState(.unauthorized)
        case .poweredOn:
            if isConnected {
                setConnectionState(.connected)
            } else if activePeripheral?.state == .connecting {
                setConnectionState(.reconnecting)
            } else {
                setConnectionState(lastConnectionState)
            }
        default:
            setConnectionState(lastConnectionState)
        }
        if currentModelNumber != nil || currentSoftwareRev != nil || currentFirmwareRev != nil || currentHardwareRev != nil || currentManufacturer != nil {
            onHardwareMetadata?(currentModelNumber, currentSoftwareRev ?? currentFirmwareRev, currentHardwareRev, currentManufacturer)
        }
        if currentSerialNumber != nil {
            onSerialNumber?(currentSerialNumber)
        }
    }

    // MARK: - Public Controls

    func startScanning(timeoutSeconds: Double = 24.0) {
        userInitiatedDisconnect = false
        reconnectAttempt = 0
        reconnectTask?.cancel()
        reconnectTask = nil
        connectTimeoutTask?.cancel()
        connectTimeoutTask = nil

        guard let cm = centralManager else {
            emitLog("Bluetooth no inicializado en este entorno.")
            return
        }

        // Cancel any hung pending connection before launching a fresh scan
        if let active = activePeripheral, active.state == .connecting {
            cm.cancelPeripheralConnection(active)
            activePeripheral = nil
        }

        switch cm.state {
        case .poweredOn:
            pendingAutoScan = false
            performScan(on: cm, timeoutSeconds: timeoutSeconds)
        case .poweredOff:
            setConnectionState(.bluetoothOff)
            emitLog("Activa el Bluetooth del iPhone para buscar la Helio Strap.")
        case .unauthorized:
            setConnectionState(.unauthorized)
            emitLog("Concede permiso de Bluetooth a Improving en Ajustes de iOS.")
        default:
            pendingAutoScan = true
            setConnectionState(.scanning)
        }
    }

    func stopScanning() {
        pendingAutoScan = false
        scanStopTask?.cancel()
        scanStopTask = nil
        centralManager?.stopScan()
        if !isConnected && activePeripheral?.state != .connecting {
            setConnectionState(.idle)
        }
    }

    /// Explicit user-triggered reconnect to the saved Helio Strap (clears prior manual disconnect and backoff).
    func manualReconnectSavedStrap() {
        userInitiatedDisconnect = false
        reconnectAttempt = 0
        reconnectTask?.cancel()
        reconnectTask = nil
        onDisconnectReason?(nil)
        connectToSavedStrapIfAvailable(allowFallbackScan: true)
    }

    func connectToSavedStrapIfAvailable(allowFallbackScan: Bool = true) {
        guard !userInitiatedDisconnect, let savedId = savedPeripheralUUID, let cm = centralManager else { return }
        guard cm.state == .poweredOn else { return }
        guard activePeripheral?.state != .connected && activePeripheral?.state != .connecting else { return }

        // 1. Check already-known peripherals by CoreBluetooth UUID
        let known = cm.retrievePeripherals(withIdentifiers: [savedId])
        if let target = known.first {
            peripheralsById[target.identifier] = target
            connect(peripheral: target, isAutoReconnect: true)
            return
        }
        // 2. Check system-connected 0x180D / Huami 0xFEE0 / 0xFEE1 devices (e.g. already linked to Zepp!)
        let connected = cm.retrieveConnectedPeripherals(withServices: Self.systemConnectedLookupServices)
        if let match = connected.first(where: { $0.identifier == savedId }) {
            peripheralsById[match.identifier] = match
            connect(peripheral: match, isAutoReconnect: true)
            return
        }
        // 3. Fallback scan after iPhone reboot when CoreBluetooth hasn't cached the peripheral UUID yet
        if allowFallbackScan && !isAppInBackground && !cm.isScanning {
            performScan(on: cm, timeoutSeconds: 14.0)
        }
    }

    func connect(peripheralId: UUID) {
        userInitiatedDisconnect = false
        reconnectAttempt = 0
        reconnectTask?.cancel()
        reconnectTask = nil
        onDisconnectReason?(nil)

        guard let cm = centralManager, cm.state == .poweredOn else {
            emitLog("Bluetooth no disponible para conectar.")
            return
        }
        if let existing = peripheralsById[peripheralId]
            ?? cm.retrievePeripherals(withIdentifiers: [peripheralId]).first
            ?? cm.retrieveConnectedPeripherals(withServices: Self.systemConnectedLookupServices).first(where: { $0.identifier == peripheralId }) {
            peripheralsById[peripheralId] = existing
            connect(peripheral: existing, isAutoReconnect: false)
        } else {
            emitLog("Dispositivo fuera de alcance; vuelve a pulsar Buscar.")
        }
    }

    /// Cancels an in-flight connection attempt or active connection cleanly.
    func disconnect() {
        userInitiatedDisconnect = true
        pendingAutoScan = false
        reconnectAttempt = 0
        reconnectTask?.cancel()
        reconnectTask = nil
        scanStopTask?.cancel()
        scanStopTask = nil
        connectTimeoutTask?.cancel()
        connectTimeoutTask = nil
        staleHrWatchdogTask?.cancel()
        staleHrWatchdogTask = nil
        batteryRefreshTask?.cancel()
        batteryRefreshTask = nil
        centralManager?.stopScan()
        if let p = activePeripheral {
            centralManager?.cancelPeripheralConnection(p)
        }
        activePeripheral = nil
        batteryCharacteristic = nil
        immediateAlertCharacteristic = nil
        standardHrNotifying = false
        resetAuthenticatedChannelState(keepCharacteristics: false)
        lastHrReceivedAt = .distantPast
        staleHrNotified = false
        onHrServiceMissing?(false)
        onHrNotifyingChanged?(false)
        onImmediateAlertSupportChanged?(false)
        onLiveHeartRate?(nil, [], .unsupported, Date())
        setConnectionState(.idle)
        emitLog("Helio Strap desconectada manualmente.")
    }

    func forgetSavedStrap() {
        disconnect()
        savedPeripheralUUID = nil
        savedDeviceName = "Amazfit Helio Strap"
        UserDefaults.standard.removeObject(forKey: Self.savedUuidKey)
        UserDefaults.standard.removeObject(forKey: Self.savedNameKey)
        discoveredById.removeAll()
        discoveredNamesById.removeAll()
        onDiscoveredDevicesChanged?([])
        currentModelNumber = nil
        currentSerialNumber = nil
        currentFirmwareRev = nil
        currentSoftwareRev = nil
        currentHardwareRev = nil
        currentManufacturer = nil
        onHardwareMetadata?(nil, nil, nil, nil)
        onSerialNumber?(nil)
        onDisconnectReason?(nil)
        emitLog("Helio Strap olvidada. Puedes enlazar otra pulsera cuando quieras.")
    }

    /// Handles iOS foreground/background transitions cleanly:
    /// pauses open foreground scans in background (conserving battery), keeps the active BLE link alive,
    /// and auto-reconnects / refreshes battery upon returning to foreground.
    func setAppInBackground(_ inBackground: Bool) {
        isAppInBackground = inBackground
        if inBackground {
            if centralManager?.isScanning == true {
                scanStopTask?.cancel()
                scanStopTask = nil
                centralManager?.stopScan()
                if !isConnected && activePeripheral?.state != .connecting {
                    setConnectionState(.idle)
                }
            }
            batteryRefreshTask?.cancel()
            batteryRefreshTask = nil
        } else {
            if isConnected {
                refreshBatteryIfAvailable()
                startBatteryRefreshLoop()
            } else if hasSavedStrap && !userInitiatedDisconnect {
                reconnectAttempt = 0
                connectToSavedStrapIfAvailable(allowFallbackScan: true)
            }
        }
    }

    /// Re-runs or starts the encrypted `0xFEE0` channel session right after the user saves a new Auth Key.
    func restartAuthenticatedSessionIfConnected() {
        authRejectedUntilKeyChange = false
        guard let p = activePeripheral, p.state == .connected else {
            if hasSavedStrap {
                connectToSavedStrapIfAvailable(allowFallbackScan: true)
            }
            return
        }
        resetAuthenticatedChannelState(keepCharacteristics: false)
        p.discoverServices(nil)
    }

    /// Stops the encrypted `0xFEE0` session cleanly when the user deletes their saved Auth Key.
    func stopAuthenticatedSession() {
        authRejectedUntilKeyChange = false
        resetAuthenticatedChannelState(keepCharacteristics: false)
        emitLog("🔓 Modo directo cifrado desactivado (usando modo Zepp / Apple Salud).")
    }

    /// Triggers an immediate on-demand GDSP historical sync (Sleep, dense HRV RMSSD, SpO₂, Skin Temp, Resp, RHR, Activity).
    func triggerDirectHistorySync(fullResync: Bool = false) {
        guard isConnected, authSession.isAuthenticated else {
            emitLog("Conecta y autentica primero la Helio Strap con tu Auth Key para sincronizar el historial directo.")
            return
        }
        let cursors = savedCursorsProvider?() ?? [:]
        authSession.triggerHistorySync(savedCursors: cursors, fullResync: fullResync)
    }

    var isChannelAuthenticated: Bool {
        authSession.isAuthenticated
    }

    func syncNativeWakeAlarm(enabled: Bool, hour: Int, minute: Int, appleWeekdays: [Int], smartWake: Bool) {
        authSession.syncNativeWakeAlarm(
            enabled: enabled,
            hour: hour,
            minute: minute,
            appleWeekdays: appleWeekdays,
            smartWake: smartWake
        )
    }

    func setNativeHealthBoolSetting(key: UInt8, enabled: Bool) {
        authSession.setHealthBoolSetting(key: key, enabled: enabled)
    }

    func setNativeContinuousHrEnabled(_ enabled: Bool) {
        authSession.setContinuousHrEnabled(enabled)
    }

    func rebootAuthenticatedStrap() {
        authSession.rebootStrap()
    }

    func pushUserProfileNow(_ payload: [UInt8]) {
        authSession.sendUserProfileNow(payload)
    }

    func startNativeSportSession(sportRawName: String, startEpoch: Int64) {
        let code = HelioSportSessionCodec.zeppSportTypeId(forSportRawName: sportRawName)
        authSession.startSportSession(sportType: code, startEpoch: startEpoch)
    }

    func pauseNativeSportSession(elapsedSeconds: Int64) {
        authSession.pauseSportSession(elapsedSeconds: elapsedSeconds)
    }

    func resumeNativeSportSession(elapsedSeconds: Int64) {
        authSession.resumeSportSession(elapsedSeconds: elapsedSeconds)
    }

    func stopNativeSportSession(elapsedSeconds: Int64, abandon: Bool = false) {
        authSession.stopSportSession(elapsedSeconds: elapsedSeconds, abandon: abandon)
    }

    private func configureAuthSessionCallbacks() {
        authSession.writeControl0016 = { [weak self] bytes in
            guard let self, let p = self.activePeripheral, p.state == .connected, let ch = self.huamiControl0016Char else { return }
            let wt: CBCharacteristicWriteType = ch.properties.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse
            p.writeValue(Data(bytes), for: ch, type: wt)
        }
        authSession.writeData0017 = { [weak self] bytes in
            guard let self, let p = self.activePeripheral, p.state == .connected, let ch = self.huamiData0017Char else { return }
            let wt: CBCharacteristicWriteType = ch.properties.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse
            p.writeValue(Data(bytes), for: ch, type: wt)
        }
        authSession.maxBleWriteLength = { [weak self] in
            guard let self, let p = self.activePeripheral else { return 20 }
            return max(p.maximumWriteValueLength(for: .withoutResponse), 20)
        }
        authSession.isStandardHrNotifying = { [weak self] in
            self?.standardHrNotifying ?? false
        }
        authSession.userProfilePayloadProvider = { [weak self] in
            self?.userProfilePayloadProvider?()
        }
        authSession.savedCursorsProvider = { [weak self] in
            self?.savedCursorsProvider?() ?? [:]
        }
        authSession.onAuthenticated = { [weak self] in
            guard let self else { return }
            self.authRejectedUntilKeyChange = false
            self.onHrServiceMissing?(false)
            self.onImmediateAlertSupportChanged?(self.authSession.supportsMotorVibrate || self.immediateAlertCharacteristic != nil)
            self.onChannelAuthStateChanged?(true, nil)
        }
        authSession.onAuthRejected = { [weak self] reason, isPermanent in
            guard let self else { return }
            if isPermanent {
                self.authRejectedUntilKeyChange = true
            }
            self.onChannelAuthStateChanged?(false, reason)
        }
        authSession.onSupportsMotorVibrateChanged = { [weak self] supported in
            guard let self else { return }
            self.onImmediateAlertSupportChanged?(supported || self.immediateAlertCharacteristic != nil)
        }
        authSession.onBattery = { [weak self] level, charging in
            self?.onBatteryPercent?(level)
            self?.onDirectBatteryChargingChanged?(charging)
        }
        authSession.onLiveHr = { [weak self] bpm in
            guard let self else { return }
            let now = Date()
            if self.lastHrReceivedAt == .distantPast {
                self.onHrNotifyingChanged?(true)
            }
            self.lastHrReceivedAt = now
            self.staleHrNotified = false
            self.onLiveHeartRate?(bpm, [], .supportedDetected, now)
        }
        authSession.onRealtimeSteps = { [weak self] totals in
            self?.onDirectRealtimeSteps?(totals)
        }
        authSession.onSyncStateChanged = { [weak self] syncing, status in
            self?.onDirectSyncStateChanged?(syncing, status)
        }
        authSession.onHistoryBundleReady = { [weak self] bundle in
            self?.onDirectHistoryBundleReady?(bundle)
        }
        authSession.onHealthSettingsChanged = { [weak self] snap in
            self?.onHealthSettingsChanged?(snap)
        }
        authSession.onNativeAlarmsChanged = { [weak self] alarms in
            self?.onNativeAlarmsChanged?(alarms)
        }
        authSession.onSleepStateChanged = { [weak self] asleep in
            self?.onSleepStateChanged?(asleep)
        }
        authSession.onHealthAlert = { [weak self] alert in
            self?.onHealthAlert?(alert)
        }
        authSession.onStrapReadiness = { [weak self] scores in
            self?.onStrapReadiness?(scores)
        }
        authSession.onPaiRecords = { [weak self] recs in
            self?.onPaiRecords?(recs)
        }
        authSession.onSportSessionPush = { [weak self] push in
            self?.onSportSessionPush?(push)
        }
        authSession.onLog = { [weak self] text in
            self?.emitLog(text)
        }
    }

    private func resetAuthenticatedChannelState(keepCharacteristics: Bool) {
        authSession.stop()
        channelSessionStarted = false
        if !keepCharacteristics {
            huamiControl0016Char = nil
            huamiData0017Char = nil
            huamiActivityData0005Char = nil
            channel0016Notifying = false
            channel0017Notifying = false
            channel0005Notifying = false
        }
        onDirectBatteryChargingChanged?(nil)
        onHealthSettingsChanged?(HelioHealthSettingsSnapshot())
        onNativeAlarmsChanged?([])
        onImmediateAlertSupportChanged?(immediateAlertCharacteristic != nil)
        onChannelAuthStateChanged?(false, nil)
        onDirectSyncStateChanged?(false, nil)
    }

    private func maybeStartAuthenticatedChannel() {
        guard !channelSessionStarted,
              !authRejectedUntilKeyChange,
              let key = HelioKeychainStore.loadAuthKey(),
              channel0016Notifying,
              channel0017Notifying else {
            return
        }
        // Only wait for 0005 when 0005 actually supports notify/indicate and hasn't failed yet
        let canWait0005 = huamiActivityData0005Char.map { $0.properties.contains(.notify) || $0.properties.contains(.indicate) } ?? false
        if canWait0005 && !channel0005Notifying {
            return
        }
        channelSessionStarted = true
        let cursors = savedCursorsProvider?() ?? [:]
        authSession.start(
            authKey: key,
            savedCursors: cursors,
            startChannelLiveHr: !standardHrNotifying,
            hasGdspDataChar: channel0005Notifying
        )
    }

    func refreshBatteryIfAvailable() {
        guard let p = activePeripheral, p.state == .connected else { return }
        if let ch = batteryCharacteristic {
            p.readValue(for: ch)
        }
        if authSession.isAuthenticated {
            authSession.pollBatteryOnce()
        }
    }

    /// Triggers physical wrist vibration on the Helio Strap:
    /// 1) Authenticated Zepp OS MotorVibrate (`0x0018`) / FindDevice (`0x001A`) when Auth Key channel is active.
    /// 2) Standard BLE Immediate Alert Service (`0x1802` / `0x2A06`) fallback if exposed.
    /// Returns `true` if a direct BLE vibration command was sent; `false` when falling back to iOS ANCS notifications.
    @discardableResult
    func triggerImmediateAlertHaptic(high: Bool = true) -> Bool {
        if authSession.vibrateWrist(high: high) {
            emitLog("📳 Vibración física directa enviada al motor Helio (\(high ? "intensa" : "suave")).")
            return true
        }
        guard let p = activePeripheral, p.state == .connected, let ch = immediateAlertCharacteristic else {
            return false
        }
        let level: UInt8 = high ? 0x02 : 0x01
        let writeType: CBCharacteristicWriteType = ch.properties.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse
        p.writeValue(Data([level]), for: ch, type: writeType)
        emitLog("📳 Vibración BLE directa enviada (0x1802 nivel \(high ? "alto" : "suave")).")
        return true
    }

    // MARK: - Internal Scan & Connection Helpers

    private func setConnectionState(_ next: HelioConnectionState) {
        lastConnectionState = next
        onConnectionStateChanged?(next)
    }

    private func performScan(on cm: CBCentralManager, timeoutSeconds: Double) {
        discoveredById.removeAll()
        onDisconnectReason?(nil)
        setConnectionState(.scanning)

        // 1. Immediately surface peripherals already connected to iOS exposing 0x180D OR Huami/Zepp 0xFEE0/0xFEE1!
        //    (Amazfit Helio Strap stays connected to iOS via Zepp — often under 0xFEE0 even when 0x180D or p.name is not cached yet!)
        let hrConnectedIds = Set(cm.retrieveConnectedPeripherals(withServices: [Self.heartRateServiceUUID]).map(\.identifier))
        let huamiConnectedIds = Set(cm.retrieveConnectedPeripherals(withServices: [Self.huamiPrimaryServiceUUID, Self.huamiSecondaryServiceUUID]).map(\.identifier))
        var seenSystemIds = Set<UUID>()
        let alreadyConnected = cm.retrieveConnectedPeripherals(withServices: Self.systemConnectedLookupServices)
        var autoConnectedSaved = false
        for p in alreadyConnected where seenSystemIds.insert(p.identifier).inserted {
            let pName = p.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if pName.lowercased().contains("whoop") { continue }
            let isSaved = (savedPeripheralUUID == p.identifier)
            let isHuami = huamiConnectedIds.contains(p.identifier)
            let isHelio = isHuami || HelioStrapBleClassifier.isLikelyHelioOrAmazfit(name: pName)
            let hasHrCached = hrConnectedIds.contains(p.identifier)
            guard isSaved || isHelio || hasHrCached else { continue }

            let resolvedName: String = {
                if !pName.isEmpty { return pName }
                if isSaved && !savedDeviceName.isEmpty { return savedDeviceName }
                return isHelio ? "Amazfit Helio Strap (enlazada en iOS)" : "Pulsera FC (conectada a iOS)"
            }()
            peripheralsById[p.identifier] = p
            discoveredNamesById[p.identifier] = resolvedName
            discoveredById[p.identifier] = HelioDiscoveredPeripheral(
                id: p.identifier,
                name: resolvedName,
                rssi: -45,
                isLikelyHelio: isHelio || isSaved,
                isSystemConnected: true
            )
            if isSaved, activePeripheral?.state != .connected && activePeripheral?.state != .connecting {
                emitLog("Helio Strap guardada detectada en iOS (\(resolvedName)); reconectando…")
                connect(peripheral: p, isAutoReconnect: true)
                autoConnectedSaved = true
            }
        }
        publishDiscoveredList()
        // If we already initiated auto-reconnect to the saved system-connected strap, skip the 24s open radio scan!
        if autoConnectedSaved { return }

        // 2. Open foreground BLE scan (`withServices: nil`) filtered in `didDiscover`!
        //    Crucial for Amazfit Helio Strap because Huami devices often advertise 0xFEE0 / SIG 0x0157 / local name
        //    WITHOUT putting 0x180D in the primary advertising packet!
        cm.scanForPeripherals(
            withServices: nil,
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: false]
        )
        emitLog("Buscando Amazfit Helio Strap (0x180D / 0xFEE0 / Zepp)…")

        scanStopTask?.cancel()
        scanStopTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(max(timeoutSeconds, 5.0) * 1_000_000_000))
            guard let self, !Task.isCancelled else { return }
            self.centralManager?.stopScan()
            if !self.isConnected && self.activePeripheral?.state != .connecting {
                self.setConnectionState(.idle)
                if self.discoveredById.isEmpty {
                    self.emitLog("No se encontró ninguna Helio Strap cerca. Comprueba Bluetooth y «Empuje de FC» en Zepp.")
                }
            }
        }
    }

    private func connect(peripheral: CBPeripheral, isAutoReconnect: Bool) {
        guard let cm = centralManager, cm.state == .poweredOn else { return }
        scanStopTask?.cancel()
        scanStopTask = nil
        cm.stopScan()

        if let prev = activePeripheral, prev.identifier != peripheral.identifier {
            resetAuthenticatedChannelState(keepCharacteristics: false)
            standardHrNotifying = false
            cm.cancelPeripheralConnection(prev)
            // Clear stale hardware metadata when switching to a different physical strap
            currentModelNumber = nil
            currentSerialNumber = nil
            currentFirmwareRev = nil
            currentSoftwareRev = nil
            currentHardwareRev = nil
            currentManufacturer = nil
            onHardwareMetadata?(nil, nil, nil, nil)
            onSerialNumber?(nil)
        }
        activePeripheral = peripheral
        batteryCharacteristic = nil
        immediateAlertCharacteristic = nil
        peripheral.delegate = self

        let candidateName = [
            peripheral.name?.trimmingCharacters(in: .whitespacesAndNewlines),
            discoveredNamesById[peripheral.identifier]?.trimmingCharacters(in: .whitespacesAndNewlines)
        ].compactMap { $0 }.first(where: { !$0.isEmpty })
        if let candidateName {
            savedDeviceName = candidateName
        }

        onHrServiceMissing?(false)
        onHrNotifyingChanged?(false)
        setConnectionState(isAutoReconnect ? .reconnecting : .connecting)
        emitLog("\(isAutoReconnect ? "Reconectando" : "Conectando") con \(savedDeviceName)…")
        cm.connect(peripheral, options: [
            CBConnectPeripheralOptionNotifyOnDisconnectionKey: false
        ])

        // Guard against CoreBluetooth hanging indefinitely ONLY on foreground manual connects.
        // For auto-reconnect or background operation (overnight Smart Alarm / R-R), NEVER cancel iOS's
        // OS-managed indefinite `cm.connect` — CoreBluetooth wakes the app automatically when the strap returns in range!
        connectTimeoutTask?.cancel()
        connectTimeoutTask = nil
        if !isAutoReconnect && !isAppInBackground {
            let targetId = peripheral.identifier
            connectTimeoutTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                guard let self, !Task.isCancelled else { return }
                guard !self.isAppInBackground else { return }
                guard let active = self.activePeripheral, active.identifier == targetId, active.state != .connected else { return }
                self.centralManager?.cancelPeripheralConnection(active)
                self.activePeripheral = nil
                let msg = "Tiempo de conexión agotado con \(self.savedDeviceName). Acerca la pulsera o abre Zepp."
                self.onDisconnectReason?(msg)
                self.emitLog("⚠ \(msg)")
                self.setConnectionState(.idle)
            }
        }
    }

    private func scheduleReconnectIfSaved() {
        guard !userInitiatedDisconnect, savedPeripheralUUID != nil else {
            setConnectionState(.idle)
            return
        }
        reconnectTask?.cancel()
        reconnectAttempt += 1
        // CRITICAL for iOS background survival (overnight Smart Alarm & R-R):
        // NEVER sleep 15–30s in background (iOS suspends the process in ~10s before `cm.connect()` executes!).
        // In background, hand `cm.connect()` back to the CoreBluetooth daemon within 0.5s so iOS holds it indefinitely.
        let delaySec: Double
        if isAppInBackground {
            delaySec = 0.5
        } else {
            let delays: [Double] = [2.0, 4.0, 8.0, 15.0, 30.0]
            delaySec = delays[min(reconnectAttempt - 1, delays.count - 1)]
        }
        setConnectionState(.reconnecting)
        if !isAppInBackground {
            emitLog("Reintentando reconexión de Helio Strap en \(Int(delaySec)) s…")
        }

        reconnectTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delaySec * 1_000_000_000))
            guard let self, !Task.isCancelled else { return }
            self.connectToSavedStrapIfAvailable(allowFallbackScan: !self.isAppInBackground)
        }
    }

    private func startStaleHrWatchdog() {
        staleHrWatchdogTask?.cancel()
        staleHrNotified = false
        noInitialHrHintLogged = false
        staleHrWatchdogTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 10_000_000_000)
                guard let self, self.isConnected else { break }
                let now = Date()
                if self.lastHrReceivedAt == .distantPast {
                    if !self.noInitialHrHintLogged && now.timeIntervalSince(self.connectedAt) > 30.0 {
                        self.noInitialHrHintLogged = true
                        self.emitLog("Conectada sin lecturas de pulso aún: comprueba que esté en la muñeca y con «Empuje de FC» activo en Zepp.")
                    }
                } else if !self.staleHrNotified && now.timeIntervalSince(self.lastHrReceivedAt) > 25.0 {
                    self.staleHrNotified = true
                    self.onLiveHeartRate?(nil, [], .unsupported, now)
                }
            }
        }
    }

    private func startBatteryRefreshLoop() {
        batteryRefreshTask?.cancel()
        guard !isAppInBackground else { return }
        batteryRefreshTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 600_000_000_000) // Every 10 minutes while foreground & connected
                guard let self, self.isConnected, !self.isAppInBackground else { break }
                self.refreshBatteryIfAvailable()
            }
        }
    }

    private func publishDiscoveredList() {
        let sorted = discoveredById.values.sorted { a, b in
            if a.isLikelyHelio != b.isLikelyHelio { return a.isLikelyHelio }
            if a.isSystemConnected != b.isSystemConnected { return a.isSystemConnected }
            return a.rssi > b.rssi
        }
        onDiscoveredDevicesChanged?(sorted)
    }

    private func emitLog(_ text: String) {
        onLog?(text)
    }

    private func inspectDiscoveredServices(on peripheral: CBPeripheral) {
        guard let services = peripheral.services else { return }
        let hasHrService = services.contains { $0.uuid == Self.heartRateServiceUUID }
        let hasHuamiService = services.contains { $0.uuid == Self.huamiPrimaryServiceUUID }
        let hasBatteryService = services.contains { $0.uuid == Self.batteryServiceUUID }
        let hasAlertService = services.contains { $0.uuid == Self.immediateAlertServiceUUID }
        let hasAuthKey = AppDistributionChannel.supportsProprietaryWearableProtocols && HelioKeychainStore.hasAuthKey
        onHrServiceMissing?(!hasHrService && !(hasHuamiService && hasAuthKey))
        if !hasHrService && !(hasHuamiService && hasAuthKey) {
            onHrNotifyingChanged?(false)
            emitLog("⚠ Conectada, pero falta el servicio de FC (0x180D). Activa «Empuje de frecuencia cardíaca» en Zepp o configura tu Auth Key para modo directo completo.")
        }
        if !hasBatteryService {
            batteryCharacteristic = nil
        }
        if !hasAlertService && !authSession.supportsMotorVibrate {
            immediateAlertCharacteristic = nil
            onImmediateAlertSupportChanged?(false)
        }
        for service in services {
            if service.uuid == Self.heartRateServiceUUID {
                peripheral.discoverCharacteristics([Self.heartRateMeasurementUUID], for: service)
            } else if service.uuid == Self.huamiPrimaryServiceUUID && hasAuthKey {
                peripheral.discoverCharacteristics([
                    Self.huamiControl0016UUID,
                    Self.huamiData0017UUID,
                    Self.huamiActivityData0005UUID
                ], for: service)
            } else if service.uuid == Self.batteryServiceUUID {
                peripheral.discoverCharacteristics([Self.batteryLevelUUID], for: service)
            } else if service.uuid == Self.immediateAlertServiceUUID {
                peripheral.discoverCharacteristics([Self.alertLevelCharUUID], for: service)
            } else if service.uuid == Self.deviceInfoServiceUUID {
                peripheral.discoverCharacteristics([
                    Self.disModelNumberUUID,
                    Self.disSerialNumberUUID,
                    Self.disFirmwareRevUUID,
                    Self.disHardwareRevUUID,
                    Self.disSoftwareRevUUID,
                    Self.disManufacturerUUID
                ], for: service)
            }
        }
    }
}

// MARK: - CBCentralManagerDelegate

extension HelioStrapBLEReader: CBCentralManagerDelegate {

    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let state = central.state
        MainActor.assumeIsolated {
            switch state {
            case .poweredOn:
                if let restored = self.pendingRestoredPeripheral {
                    self.pendingRestoredPeripheral = nil
                    restored.delegate = self
                    switch restored.state {
                    case .connected:
                        self.activePeripheral = restored
                        self.reconnectAttempt = 0
                        self.connectedAt = Date()
                        self.lastHrReceivedAt = .distantPast
                        self.setConnectionState(.connected)
                        self.startStaleHrWatchdog()
                        self.startBatteryRefreshLoop()
                        if let existing = restored.services, !existing.isEmpty {
                            self.inspectDiscoveredServices(on: restored)
                        } else {
                            restored.discoverServices(nil)
                        }
                    case .connecting:
                        self.activePeripheral = restored
                        self.setConnectionState(.reconnecting)
                    default:
                        if self.savedPeripheralUUID != nil && !self.userInitiatedDisconnect {
                            self.connectToSavedStrapIfAvailable(allowFallbackScan: !self.isAppInBackground)
                        }
                    }
                    return
                }
                if self.pendingAutoScan {
                    self.pendingAutoScan = false
                    self.performScan(on: central, timeoutSeconds: 24.0)
                } else if self.isConnected, let active = self.activePeripheral {
                    self.setConnectionState(.connected)
                    if let existing = active.services, !existing.isEmpty {
                        self.inspectDiscoveredServices(on: active)
                    } else {
                        active.discoverServices(nil)
                    }
                } else if self.savedPeripheralUUID != nil && !self.userInitiatedDisconnect {
                    self.connectToSavedStrapIfAvailable(allowFallbackScan: !self.isAppInBackground)
                }
            case .poweredOff, .resetting:
                self.connectTimeoutTask?.cancel()
                self.staleHrWatchdogTask?.cancel()
                self.batteryRefreshTask?.cancel()
                self.activePeripheral = nil
                self.batteryCharacteristic = nil
                self.immediateAlertCharacteristic = nil
                self.standardHrNotifying = false
                self.resetAuthenticatedChannelState(keepCharacteristics: false)
                self.onLiveHeartRate?(nil, [], .unsupported, Date())
                self.setConnectionState(state == .poweredOff ? .bluetoothOff : .reconnecting)
            case .unauthorized:
                self.setConnectionState(.unauthorized)
            default:
                break
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
        let restored = (dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral]) ?? []
        MainActor.assumeIsolated {
            guard let p = restored.first else { return }
            self.peripheralsById[p.identifier] = p
            p.delegate = self
            // Defer all GATT discovery until `centralManagerDidUpdateState(.poweredOn)` — calling `discoverServices`
            // while central.state == .unknown is dropped by CoreBluetooth!
            self.pendingRestoredPeripheral = p
            if p.state == .connected {
                self.activePeripheral = p
                self.setConnectionState(.connected)
            } else if p.state == .connecting {
                self.activePeripheral = p
                self.setConnectionState(.reconnecting)
            } else {
                self.activePeripheral = nil
            }
        }
    }

    nonisolated func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        let advName = (advertisementData[CBAdvertisementDataLocalNameKey] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let serviceUUIDs = ((advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID]) ?? [])
            + ((advertisementData[CBAdvertisementDataOverflowServiceUUIDsKey] as? [CBUUID]) ?? [])
        let mfgData = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data
        let rssiVal = RSSI.intValue

        MainActor.assumeIsolated {
            let rawName = (advName?.isEmpty == false ? advName : peripheral.name)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let isSaved = (self.savedPeripheralUUID == peripheral.identifier)
            guard HelioStrapBleClassifier.shouldIncludeDiscoveredPeripheral(
                name: rawName,
                serviceUUIDs: serviceUUIDs,
                manufacturerData: mfgData,
                isSavedMatch: isSaved
            ) else { return }

            let isHelio = HelioStrapBleClassifier.isLikelyHelioOrAmazfit(
                name: rawName,
                serviceUUIDs: serviceUUIDs,
                manufacturerData: mfgData
            )
            let displayName: String = {
                if !rawName.isEmpty { return rawName }
                if isSaved && !self.savedDeviceName.isEmpty { return self.savedDeviceName }
                if isHelio { return "Amazfit Helio (\(peripheral.identifier.uuidString.prefix(4)))" }
                return "Sensor FC BLE (\(peripheral.identifier.uuidString.prefix(4)))"
            }()

            self.peripheralsById[peripheral.identifier] = peripheral
            self.discoveredNamesById[peripheral.identifier] = displayName
            let existingSysConn = self.discoveredById[peripheral.identifier]?.isSystemConnected ?? false
            self.discoveredById[peripheral.identifier] = HelioDiscoveredPeripheral(
                id: peripheral.identifier,
                name: displayName,
                rssi: rssiVal == 127 ? -75 : rssiVal,
                isLikelyHelio: isHelio || isSaved,
                isSystemConnected: existingSysConn
            )
            self.publishDiscoveredList()

            if isSaved,
               !self.userInitiatedDisconnect,
               self.activePeripheral?.state != .connected && self.activePeripheral?.state != .connecting {
                self.connect(peripheral: peripheral, isAutoReconnect: true)
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        MainActor.assumeIsolated {
            self.scanStopTask?.cancel()
            self.scanStopTask = nil
            central.stopScan()
            self.connectTimeoutTask?.cancel()
            self.connectTimeoutTask = nil
            self.reconnectAttempt = 0
            self.reconnectTask?.cancel()
            self.reconnectTask = nil
            self.activePeripheral = peripheral
            self.batteryCharacteristic = nil
            self.immediateAlertCharacteristic = nil
            self.standardHrNotifying = false
            self.resetAuthenticatedChannelState(keepCharacteristics: false)
            self.onImmediateAlertSupportChanged?(false)
            self.connectedAt = Date()
            self.lastHrReceivedAt = .distantPast
            self.staleHrNotified = false
            self.noInitialHrHintLogged = false
            peripheral.delegate = self

            self.savedPeripheralUUID = peripheral.identifier
            UserDefaults.standard.set(peripheral.identifier.uuidString, forKey: Self.savedUuidKey)
            let resolvedName = [
                peripheral.name?.trimmingCharacters(in: .whitespacesAndNewlines),
                self.discoveredNamesById[peripheral.identifier]?.trimmingCharacters(in: .whitespacesAndNewlines)
            ].compactMap { $0 }.first(where: { !$0.isEmpty })
            if let resolvedName {
                self.savedDeviceName = resolvedName
                UserDefaults.standard.set(resolvedName, forKey: Self.savedNameKey)
            }

            self.onDisconnectReason?(nil)
            self.onHrServiceMissing?(false)
            self.setConnectionState(.connected)
            self.emitLog("✓ Conectada a \(self.savedDeviceName). Descubriendo servicios GATT…")
            self.startStaleHrWatchdog()
            self.startBatteryRefreshLoop()

            // Discover all services so we both subscribe 0x180D/0x180F/0x180A AND explicitly detect when 0x180D is disabled in Zepp!
            peripheral.discoverServices(nil)
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        let errDesc = error?.localizedDescription ?? "error desconocido"
        let failedId = peripheral.identifier
        MainActor.assumeIsolated {
            self.connectTimeoutTask?.cancel()
            self.connectTimeoutTask = nil
            if self.activePeripheral?.identifier == failedId {
                self.activePeripheral = nil
            }
            self.onDisconnectReason?("Error al conectar: \(errDesc)")
            self.emitLog("Error al conectar con Helio Strap: \(errDesc)")
            self.scheduleReconnectIfSaved()
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        let errDesc = error?.localizedDescription
        let disconnectedId = peripheral.identifier
        MainActor.assumeIsolated {
            // Ignore stale disconnect callbacks from a previously swapped-out peripheral!
            guard self.activePeripheral == nil || self.activePeripheral?.identifier == disconnectedId else { return }
            self.activePeripheral = nil
            self.batteryCharacteristic = nil
            self.immediateAlertCharacteristic = nil
            self.standardHrNotifying = false
            self.resetAuthenticatedChannelState(keepCharacteristics: false)
            self.connectTimeoutTask?.cancel()
            self.connectTimeoutTask = nil
            self.staleHrWatchdogTask?.cancel()
            self.staleHrWatchdogTask = nil
            self.batteryRefreshTask?.cancel()
            self.batteryRefreshTask = nil
            self.lastHrReceivedAt = .distantPast
            self.staleHrNotified = false
            self.onHrServiceMissing?(false)
            self.onHrNotifyingChanged?(false)
            self.onImmediateAlertSupportChanged?(false)
            self.onLiveHeartRate?(nil, [], .unsupported, Date())
            if self.userInitiatedDisconnect {
                self.onDisconnectReason?(nil)
                self.setConnectionState(.idle)
            } else {
                let reason = errDesc ?? "conexión interrumpida"
                self.onDisconnectReason?(reason)
                self.emitLog("Helio Strap desconectada (\(reason)).")
                self.scheduleReconnectIfSaved()
            }
        }
    }
}

// MARK: - CBPeripheralDelegate

extension HelioStrapBLEReader: CBPeripheralDelegate {

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        let errDesc = error?.localizedDescription
        MainActor.assumeIsolated {
            guard self.activePeripheral?.identifier == peripheral.identifier else { return }
            if let errDesc {
                self.emitLog("Error descubriendo servicios GATT: \(errDesc)")
                return
            }
            self.inspectDiscoveredServices(on: peripheral)
        }
    }

    /// Triggered live by iOS whenever the Helio Strap adds/removes GATT services (e.g. toggling «Empuje de FC» in Zepp!).
    nonisolated func peripheral(_ peripheral: CBPeripheral, didModifyServices invalidatedServices: [CBService]) {
        let invalidatedIds = Set(invalidatedServices.map(\.uuid))
        MainActor.assumeIsolated {
            guard self.activePeripheral?.identifier == peripheral.identifier, peripheral.state == .connected else { return }
            if invalidatedIds.contains(Self.heartRateServiceUUID) {
                self.onHrNotifyingChanged?(false)
            }
            if invalidatedIds.contains(Self.batteryServiceUUID) {
                self.batteryCharacteristic = nil
            }
            if invalidatedIds.contains(Self.immediateAlertServiceUUID) {
                self.immediateAlertCharacteristic = nil
                self.onImmediateAlertSupportChanged?(self.authSession.supportsMotorVibrate)
            }
            if invalidatedIds.contains(Self.huamiPrimaryServiceUUID) {
                self.resetAuthenticatedChannelState(keepCharacteristics: false)
            }
            self.emitLog("↻ Servicios GATT de Helio actualizados; re-descubriendo FC (0x180D)…")
            peripheral.discoverServices(nil)
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        let errDesc = error?.localizedDescription
        MainActor.assumeIsolated {
            guard self.activePeripheral?.identifier == peripheral.identifier else { return }
            if let errDesc {
                self.emitLog("Error descubriendo características (\(service.uuid.uuidString)): \(errDesc)")
                return
            }
            guard let chars = service.characteristics else { return }
            var restoredAlreadyNotifying = false
            for ch in chars {
                if ch.uuid == Self.heartRateMeasurementUUID {
                    if ch.isNotifying {
                        self.standardHrNotifying = true
                        self.onHrNotifyingChanged?(true)
                        self.onHrServiceMissing?(false)
                    } else if ch.properties.contains(.notify) || ch.properties.contains(.indicate) {
                        peripheral.setNotifyValue(true, for: ch)
                    } else {
                        self.emitLog("⚠ Característica 0x2A37 sin soporte de notificaciones.")
                    }
                } else if ch.uuid == Self.huamiControl0016UUID {
                    self.huamiControl0016Char = ch
                    if ch.isNotifying {
                        self.channel0016Notifying = true
                        restoredAlreadyNotifying = true
                    } else if ch.properties.contains(.notify) || ch.properties.contains(.indicate) {
                        peripheral.setNotifyValue(true, for: ch)
                    }
                } else if ch.uuid == Self.huamiData0017UUID {
                    self.huamiData0017Char = ch
                    if ch.isNotifying {
                        self.channel0017Notifying = true
                        restoredAlreadyNotifying = true
                    } else if ch.properties.contains(.notify) || ch.properties.contains(.indicate) {
                        peripheral.setNotifyValue(true, for: ch)
                    }
                } else if ch.uuid == Self.huamiActivityData0005UUID {
                    self.huamiActivityData0005Char = ch
                    if ch.isNotifying {
                        self.channel0005Notifying = true
                        restoredAlreadyNotifying = true
                    } else if ch.properties.contains(.notify) || ch.properties.contains(.indicate) {
                        peripheral.setNotifyValue(true, for: ch)
                    }
                } else if ch.uuid == Self.batteryLevelUUID {
                    self.batteryCharacteristic = ch
                    peripheral.readValue(for: ch)
                    if ch.properties.contains(.notify) {
                        peripheral.setNotifyValue(true, for: ch)
                    }
                } else if ch.uuid == Self.alertLevelCharUUID {
                    self.immediateAlertCharacteristic = ch
                    self.onImmediateAlertSupportChanged?(true)
                    self.emitLog("✓ Servicio de alerta vibratoria directa (0x1802) disponible.")
                } else if ch.uuid == Self.disModelNumberUUID
                            || ch.uuid == Self.disSerialNumberUUID
                            || ch.uuid == Self.disFirmwareRevUUID
                            || ch.uuid == Self.disHardwareRevUUID
                            || ch.uuid == Self.disSoftwareRevUUID
                            || ch.uuid == Self.disManufacturerUUID {
                    peripheral.readValue(for: ch)
                }
            }
            if restoredAlreadyNotifying {
                self.maybeStartAuthenticatedChannel()
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        let uuid = characteristic.uuid
        let isNotifying = characteristic.isNotifying
        let errDesc = error?.localizedDescription
        MainActor.assumeIsolated {
            guard self.activePeripheral?.identifier == peripheral.identifier else { return }
            if uuid == Self.heartRateMeasurementUUID {
                if let errDesc {
                    self.standardHrNotifying = false
                    self.onHrNotifyingChanged?(false)
                    self.emitLog("⚠ Error al suscribir FC (0x2A37): \(errDesc)")
                } else {
                    self.standardHrNotifying = isNotifying
                    self.onHrNotifyingChanged?(isNotifying)
                    if isNotifying {
                        self.onHrServiceMissing?(false)
                        self.authSession.stopAuthenticatedLiveHrIfNeeded()
                        self.emitLog("♥ Pulso en directo activo (0x2A37).")
                    }
                }
            } else if uuid == Self.huamiControl0016UUID {
                self.channel0016Notifying = (errDesc == nil && isNotifying)
                self.maybeStartAuthenticatedChannel()
            } else if uuid == Self.huamiData0017UUID {
                self.channel0017Notifying = (errDesc == nil && isNotifying)
                self.maybeStartAuthenticatedChannel()
            } else if uuid == Self.huamiActivityData0005UUID {
                if errDesc != nil {
                    self.huamiActivityData0005Char = nil
                    self.channel0005Notifying = false
                } else {
                    self.channel0005Notifying = isNotifying
                }
                self.maybeStartAuthenticatedChannel()
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard error == nil, let data = characteristic.value, !data.isEmpty else { return }
        let uuid = characteristic.uuid
        let bytes = [UInt8](data)
        let now = Date()

        MainActor.assumeIsolated {
            guard self.activePeripheral?.identifier == peripheral.identifier else { return }
            if uuid == Self.huamiControl0016UUID {
                self.authSession.onControl0016Notification(bytes)
                return
            }
            if uuid == Self.huamiData0017UUID {
                self.authSession.onData0017Notification(bytes)
                return
            }
            if uuid == Self.huamiActivityData0005UUID {
                self.authSession.onGdspData0005Notification(bytes)
                return
            }
            if uuid == Self.heartRateMeasurementUUID {
                guard let parsed = StandardHeartRate.parse(bytes) else { return }
                let cleanHr = HelioStrapBleClassifier.sanitizeLiveHr(bpm: parsed.hr, contact: parsed.contact)
                let cleanRr = parsed.contact == .supportedNotDetected
                    ? []
                    : HelioStrapBleClassifier.extractValidRrIntervals(rrStandardMs: parsed.rr, rrRawTicks: parsed.rrRawTicks)
                if cleanHr != nil {
                    self.lastHrReceivedAt = now
                    self.staleHrNotified = false
                }
                self.onLiveHeartRate?(cleanHr, cleanRr, parsed.contact, now)
            } else if uuid == Self.batteryLevelUUID, let pct = bytes.first {
                let clamped = min(max(Int(pct), 0), 100)
                self.onBatteryPercent?(clamped)
            } else if uuid == Self.disModelNumberUUID
                        || uuid == Self.disSerialNumberUUID
                        || uuid == Self.disFirmwareRevUUID
                        || uuid == Self.disHardwareRevUUID
                        || uuid == Self.disSoftwareRevUUID
                        || uuid == Self.disManufacturerUUID {
                let text = String(bytes: bytes, encoding: .utf8)?
                    .trimmingCharacters(in: CharacterSet.controlCharacters.union(.whitespacesAndNewlines))
                guard let text, !text.isEmpty else { return }
                if uuid == Self.disModelNumberUUID { self.currentModelNumber = text }
                if uuid == Self.disSerialNumberUUID {
                    self.currentSerialNumber = text
                    self.onSerialNumber?(text)
                }
                if uuid == Self.disFirmwareRevUUID { self.currentFirmwareRev = text }
                if uuid == Self.disSoftwareRevUUID { self.currentSoftwareRev = text }
                if uuid == Self.disHardwareRevUUID { self.currentHardwareRev = text }
                if uuid == Self.disManufacturerUUID { self.currentManufacturer = text }
                // Prefer Software Revision (0x2A28) for Helio Strap Zepp OS version, with Firmware Revision (0x2A26) fallback.
                self.onHardwareMetadata?(
                    self.currentModelNumber,
                    self.currentSoftwareRev ?? self.currentFirmwareRev,
                    self.currentHardwareRev,
                    self.currentManufacturer
                )
            }
        }
    }
}
