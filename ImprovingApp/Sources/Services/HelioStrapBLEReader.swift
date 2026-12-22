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

    /// Identifies Amazfit Helio Strap (model A2445) and Zepp / Huami wearables from advertising or DIS metadata.
    static func isLikelyHelioOrAmazfit(
        name: String?,
        manufacturerName: String? = nil,
        modelNumber: String? = nil
    ) -> Bool {
        let joined = [name, manufacturerName, modelNumber]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .joined(separator: " ")
        guard !joined.isEmpty else { return false }
        let markers = ["helio", "amazfit", "zepp", "a2445", "huami"]
        return markers.contains { joined.contains($0) }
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
    var hardwareRevision: String? = nil
    var manufacturerName: String? = nil
    var discoveredDevices: [HelioDiscoveredPeripheral] = []
    var packetsReceived: Int = 0
    var lastLiveHrEpoch: Double? = nil
    var lastDisconnectReason: String? = nil
    var bleLogs: [String] = [
        "Activa «Empuje de FC» (Heart Rate Push) en Zepp y pulsa Buscar para enlazar tu Amazfit Helio Strap."
    ]
}

/// Dedicated 100%-standards-based Bluetooth Low Energy reader for the **Amazfit Helio Strap (A2445)**
/// (and compatible standard BLE Heart Rate straps):
/// - Heart Rate Service (`0x180D`) → Heart Rate Measurement (`0x2A37`): live unfiltered BPM, sensor contact & beat-to-beat R-R intervals.
/// - Battery Service (`0x180F`) → Battery Level (`0x2A19`): live battery percentage.
/// - Device Information Service (`0x180A`): model number, firmware revision, hardware revision & manufacturer.
///
/// Runs on its own `CBCentralManager` (with state restoration) so WHOOP BLE and Helio Strap operate independently.
@MainActor
final class HelioStrapBLEReader: NSObject {

    static let shared = HelioStrapBLEReader(startCentralManager: true)

    nonisolated static let heartRateServiceUUID      = CBUUID(string: "180D")
    nonisolated static let heartRateMeasurementUUID  = CBUUID(string: "2A37")
    nonisolated static let batteryServiceUUID        = CBUUID(string: "180F")
    nonisolated static let batteryLevelUUID          = CBUUID(string: "2A19")
    nonisolated static let deviceInfoServiceUUID     = CBUUID(string: "180A")
    nonisolated static let disModelNumberUUID        = CBUUID(string: "2A24")
    nonisolated static let disFirmwareRevUUID        = CBUUID(string: "2A26")
    nonisolated static let disHardwareRevUUID        = CBUUID(string: "2A27")
    nonisolated static let disManufacturerUUID       = CBUUID(string: "2A29")

    private static let savedUuidKey = "improving_helio_saved_peripheral_uuid_v1"
    private static let savedNameKey = "improving_helio_saved_device_name_v1"
    private static let restoreIdentifier = "com.improving.helio.strap.central"

    private var centralManager: CBCentralManager?
    private var activePeripheral: CBPeripheral?
    private var peripheralsById: [UUID: CBPeripheral] = [:]
    private var reconnectTask: Task<Void, Never>?
    private var scanStopTask: Task<Void, Never>?
    private var staleHrWatchdogTask: Task<Void, Never>?
    private var reconnectAttempt: Int = 0
    private var userInitiatedDisconnect: Bool = false
    private var pendingAutoScan: Bool = false
    private var lastHrReceivedAt: Date = .distantPast
    private var staleHrNotified: Bool = false

    private(set) var savedPeripheralUUID: UUID?
    private(set) var savedDeviceName: String

    // Callbacks wired by `ImprovingStore`
    var onConnectionStateChanged: ((HelioConnectionState) -> Void)?
    var onDiscoveredDevicesChanged: (([HelioDiscoveredPeripheral]) -> Void)?
    var onLiveHeartRate: ((Int?, [Int], StandardHRContact, Date) -> Void)?
    var onBatteryPercent: ((Int) -> Void)?
    var onHardwareMetadata: ((String?, String?, String?, String?) -> Void)?
    var onLog: ((String) -> Void)?

    private var discoveredById: [UUID: HelioDiscoveredPeripheral] = [:]
    private var currentModelNumber: String?
    private var currentFirmwareRev: String?
    private var currentHardwareRev: String?
    private var currentManufacturer: String?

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

        if startCentralManager {
            let options: [String: Any] = [
                CBCentralManagerOptionShowPowerAlertKey: false,
                CBCentralManagerOptionRestoreIdentifierKey: Self.restoreIdentifier
            ]
            self.centralManager = CBCentralManager(delegate: self, queue: .main, options: options)
        }
    }

    // MARK: - Public Controls

    func startScanning(timeoutSeconds: Double = 22.0) {
        userInitiatedDisconnect = false
        reconnectTask?.cancel()
        reconnectTask = nil

        guard let cm = centralManager else {
            emitLog("Bluetooth no inicializado en este entorno.")
            return
        }

        switch cm.state {
        case .poweredOn:
            pendingAutoScan = false
            performScan(on: cm, timeoutSeconds: timeoutSeconds)
        case .poweredOff:
            onConnectionStateChanged?(.bluetoothOff)
            emitLog("Activa el Bluetooth del iPhone para buscar la Helio Strap.")
        case .unauthorized:
            onConnectionStateChanged?(.unauthorized)
            emitLog("Concede permiso de Bluetooth a Improving en Ajustes de iOS.")
        default:
            pendingAutoScan = true
            onConnectionStateChanged?(.scanning)
        }
    }

    func stopScanning() {
        pendingAutoScan = false
        scanStopTask?.cancel()
        scanStopTask = nil
        centralManager?.stopScan()
        if !isConnected && activePeripheral?.state != .connecting {
            onConnectionStateChanged?(.idle)
        }
    }

    func connectToSavedStrapIfAvailable() {
        guard !userInitiatedDisconnect, let savedId = savedPeripheralUUID, let cm = centralManager else { return }
        guard cm.state == .poweredOn else { return }
        guard activePeripheral?.state != .connected && activePeripheral?.state != .connecting else { return }

        // 1. Check already-known peripherals by UUID
        let known = cm.retrievePeripherals(withIdentifiers: [savedId])
        if let target = known.first {
            peripheralsById[target.identifier] = target
            connect(peripheral: target, isAutoReconnect: true)
            return
        }
        // 2. Check system-connected 0x180D devices (e.g. already connected via Zepp!)
        let connected = cm.retrieveConnectedPeripherals(withServices: [Self.heartRateServiceUUID])
        if let match = connected.first(where: { $0.identifier == savedId }) {
            peripheralsById[match.identifier] = match
            connect(peripheral: match, isAutoReconnect: true)
            return
        }
        // 3. Fallback after iPhone reboot when CoreBluetooth hasn't cached the peripheral UUID yet
        if !cm.isScanning {
            performScan(on: cm, timeoutSeconds: 12.0)
        }
    }

    func connect(peripheralId: UUID) {
        userInitiatedDisconnect = false
        reconnectTask?.cancel()
        reconnectTask = nil
        guard let cm = centralManager, cm.state == .poweredOn else {
            emitLog("Bluetooth no disponible para conectar.")
            return
        }
        if let existing = peripheralsById[peripheralId] ?? cm.retrievePeripherals(withIdentifiers: [peripheralId]).first {
            peripheralsById[peripheralId] = existing
            connect(peripheral: existing, isAutoReconnect: false)
        } else {
            emitLog("Dispositivo fuera de alcance; vuelve a pulsar Buscar.")
        }
    }

    func disconnect() {
        userInitiatedDisconnect = true
        pendingAutoScan = false
        reconnectTask?.cancel()
        reconnectTask = nil
        scanStopTask?.cancel()
        scanStopTask = nil
        staleHrWatchdogTask?.cancel()
        staleHrWatchdogTask = nil
        centralManager?.stopScan()
        if let p = activePeripheral {
            centralManager?.cancelPeripheralConnection(p)
        }
        activePeripheral = nil
        onLiveHeartRate?(nil, [], .unsupported, Date())
        onConnectionStateChanged?(.idle)
        emitLog("Helio Strap desconectada manualmente.")
    }

    func forgetSavedStrap() {
        disconnect()
        savedPeripheralUUID = nil
        savedDeviceName = "Amazfit Helio Strap"
        UserDefaults.standard.removeObject(forKey: Self.savedUuidKey)
        UserDefaults.standard.removeObject(forKey: Self.savedNameKey)
        discoveredById.removeAll()
        onDiscoveredDevicesChanged?([])
        currentModelNumber = nil
        currentFirmwareRev = nil
        currentHardwareRev = nil
        currentManufacturer = nil
        onHardwareMetadata?(nil, nil, nil, nil)
        emitLog("Helio Strap olvidada. Puedes enlazar otra pulsera cuando quieras.")
    }

    // MARK: - Internal Scan & Connection Helpers

    private func performScan(on cm: CBCentralManager, timeoutSeconds: Double) {
        discoveredById.removeAll()
        onConnectionStateChanged?(.scanning)

        // Immediately surface peripherals already connected to iOS exposing standard HR (0x180D)
        // (Amazfit Helio Strap stays connected to iOS via Zepp while broadcasting 0x180D!)
        let alreadyConnected = cm.retrieveConnectedPeripherals(withServices: [Self.heartRateServiceUUID])
        for p in alreadyConnected {
            let pName = p.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            // Skip WHOOP straps so users with both WHOOP + Helio never cross-bind by mistake
            if pName.lowercased().contains("whoop") { continue }
            let resolvedName = pName.isEmpty ? "Pulsera FC (conectada a iOS)" : pName
            let isHelio = HelioStrapBleClassifier.isLikelyHelioOrAmazfit(name: pName)
            peripheralsById[p.identifier] = p
            discoveredById[p.identifier] = HelioDiscoveredPeripheral(
                id: p.identifier,
                name: resolvedName,
                rssi: -45,
                isLikelyHelio: isHelio,
                isSystemConnected: true
            )
            if let saved = savedPeripheralUUID, saved == p.identifier,
               activePeripheral?.state != .connected && activePeripheral?.state != .connecting {
                emitLog("Helio Strap guardada detectada en iOS (\(resolvedName)); reconectando…")
                connect(peripheral: p, isAutoReconnect: true)
            }
        }
        publishDiscoveredList()

        cm.scanForPeripherals(
            withServices: [Self.heartRateServiceUUID],
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: false]
        )
        emitLog("Buscando Amazfit Helio Strap / sensores BLE 0x180D…")

        scanStopTask?.cancel()
        scanStopTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(max(timeoutSeconds, 5.0) * 1_000_000_000))
            guard let self, !Task.isCancelled else { return }
            self.centralManager?.stopScan()
            if !self.isConnected && self.activePeripheral?.state != .connecting {
                self.onConnectionStateChanged?(.idle)
                if self.discoveredById.isEmpty {
                    self.emitLog("No se encontró ninguna Helio Strap con «Empuje de FC» activo.")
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
            cm.cancelPeripheralConnection(prev)
        }
        activePeripheral = peripheral
        peripheral.delegate = self

        let cleanName = peripheral.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !cleanName.isEmpty {
            savedDeviceName = cleanName
        }
        onConnectionStateChanged?(isAutoReconnect ? .reconnecting : .connecting)
        emitLog("\(isAutoReconnect ? "Reconectando" : "Conectando") con \(savedDeviceName)…")
        cm.connect(peripheral, options: [
            CBConnectPeripheralOptionNotifyOnDisconnectionKey: false
        ])
    }

    private func scheduleReconnectIfSaved() {
        guard !userInitiatedDisconnect, savedPeripheralUUID != nil else { return }
        reconnectTask?.cancel()
        reconnectAttempt += 1
        let delays: [Double] = [2.0, 4.0, 8.0, 15.0, 30.0]
        let delaySec = delays[min(reconnectAttempt - 1, delays.count - 1)]
        onConnectionStateChanged?(.reconnecting)
        emitLog("Reintentando reconexión de Helio Strap en \(Int(delaySec)) s…")

        reconnectTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delaySec * 1_000_000_000))
            guard let self, !Task.isCancelled else { return }
            self.connectToSavedStrapIfAvailable()
        }
    }

    private func startStaleHrWatchdog() {
        staleHrWatchdogTask?.cancel()
        staleHrNotified = false
        staleHrWatchdogTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 10_000_000_000)
                guard let self, self.isConnected else { break }
                if !self.staleHrNotified && Date().timeIntervalSince(self.lastHrReceivedAt) > 25.0 && self.lastHrReceivedAt != .distantPast {
                    self.staleHrNotified = true
                    self.onLiveHeartRate?(nil, [], .unsupported, Date())
                }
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
}

// MARK: - CBCentralManagerDelegate

extension HelioStrapBLEReader: CBCentralManagerDelegate {

    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let state = central.state
        MainActor.assumeIsolated {
            switch state {
            case .poweredOn:
                if self.pendingAutoScan {
                    self.pendingAutoScan = false
                    self.performScan(on: central, timeoutSeconds: 22.0)
                } else if self.savedPeripheralUUID != nil && !self.userInitiatedDisconnect && !self.isConnected {
                    self.connectToSavedStrapIfAvailable()
                }
            case .poweredOff:
                self.onLiveHeartRate?(nil, [], .unsupported, Date())
                self.onConnectionStateChanged?(.bluetoothOff)
            case .unauthorized:
                self.onConnectionStateChanged?(.unauthorized)
            default:
                break
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
        let restored = (dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral]) ?? []
        MainActor.assumeIsolated {
            if let p = restored.first {
                self.peripheralsById[p.identifier] = p
                self.activePeripheral = p
                p.delegate = self
                if p.state == .connected {
                    self.onConnectionStateChanged?(.connected)
                    self.startStaleHrWatchdog()
                    p.discoverServices([
                        Self.heartRateServiceUUID,
                        Self.batteryServiceUUID,
                        Self.deviceInfoServiceUUID
                    ])
                }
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
        let rssiVal = RSSI.intValue
        MainActor.assumeIsolated {
            let rawName = (advName?.isEmpty == false ? advName : peripheral.name)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            // Ignore WHOOP peripherals so WHOOP and Helio scanners stay cleanly separated
            if rawName.lowercased().contains("whoop") { return }

            let isHelio = HelioStrapBleClassifier.isLikelyHelioOrAmazfit(name: rawName)
            let displayName = rawName.isEmpty ? "Sensor FC BLE (\(peripheral.identifier.uuidString.prefix(4)))" : rawName
            self.peripheralsById[peripheral.identifier] = peripheral
            self.discoveredById[peripheral.identifier] = HelioDiscoveredPeripheral(
                id: peripheral.identifier,
                name: displayName,
                rssi: rssiVal == 127 ? -75 : rssiVal,
                isLikelyHelio: isHelio,
                isSystemConnected: false
            )
            self.publishDiscoveredList()

            if let savedId = self.savedPeripheralUUID, savedId == peripheral.identifier,
               !self.userInitiatedDisconnect,
               self.activePeripheral?.state != .connected && self.activePeripheral?.state != .connecting {
                self.connect(peripheral: peripheral, isAutoReconnect: true)
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        MainActor.assumeIsolated {
            self.reconnectAttempt = 0
            self.reconnectTask?.cancel()
            self.reconnectTask = nil
            self.activePeripheral = peripheral
            peripheral.delegate = self

            self.savedPeripheralUUID = peripheral.identifier
            UserDefaults.standard.set(peripheral.identifier.uuidString, forKey: Self.savedUuidKey)
            if let pName = peripheral.name?.trimmingCharacters(in: .whitespacesAndNewlines), !pName.isEmpty {
                self.savedDeviceName = pName
                UserDefaults.standard.set(pName, forKey: Self.savedNameKey)
            }

            self.onConnectionStateChanged?(.connected)
            self.emitLog("✓ Conectada a \(self.savedDeviceName). Suscribiendo FC (0x180D) y batería (0x180F)…")
            self.startStaleHrWatchdog()

            peripheral.discoverServices([
                Self.heartRateServiceUUID,
                Self.batteryServiceUUID,
                Self.deviceInfoServiceUUID
            ])
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        let errDesc = error?.localizedDescription ?? "error desconocido"
        MainActor.assumeIsolated {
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
            self.staleHrWatchdogTask?.cancel()
            self.staleHrWatchdogTask = nil
            self.staleHrNotified = false
            self.onLiveHeartRate?(nil, [], .unsupported, Date())
            if self.userInitiatedDisconnect {
                self.onConnectionStateChanged?(.idle)
            } else {
                self.emitLog("Helio Strap desconectada\(errDesc.map { ": \($0)" } ?? "").")
                self.scheduleReconnectIfSaved()
            }
        }
    }
}

// MARK: - CBPeripheralDelegate

extension HelioStrapBLEReader: CBPeripheralDelegate {

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        MainActor.assumeIsolated {
            guard error == nil, let services = peripheral.services else { return }
            for service in services {
                if service.uuid == Self.heartRateServiceUUID {
                    peripheral.discoverCharacteristics([Self.heartRateMeasurementUUID], for: service)
                } else if service.uuid == Self.batteryServiceUUID {
                    peripheral.discoverCharacteristics([Self.batteryLevelUUID], for: service)
                } else if service.uuid == Self.deviceInfoServiceUUID {
                    peripheral.discoverCharacteristics([
                        Self.disModelNumberUUID,
                        Self.disFirmwareRevUUID,
                        Self.disHardwareRevUUID,
                        Self.disManufacturerUUID
                    ], for: service)
                }
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        MainActor.assumeIsolated {
            guard error == nil, let chars = service.characteristics else { return }
            for ch in chars {
                if ch.uuid == Self.heartRateMeasurementUUID {
                    peripheral.setNotifyValue(true, for: ch)
                    self.emitLog("♥ Pulso y R-R en directo activos (0x2A37).")
                } else if ch.uuid == Self.batteryLevelUUID {
                    peripheral.readValue(for: ch)
                    if ch.properties.contains(.notify) {
                        peripheral.setNotifyValue(true, for: ch)
                    }
                } else if ch.uuid == Self.disModelNumberUUID
                            || ch.uuid == Self.disFirmwareRevUUID
                            || ch.uuid == Self.disHardwareRevUUID
                            || ch.uuid == Self.disManufacturerUUID {
                    peripheral.readValue(for: ch)
                }
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard error == nil, let data = characteristic.value, !data.isEmpty else { return }
        let uuid = characteristic.uuid
        let bytes = [UInt8](data)
        let now = Date()

        MainActor.assumeIsolated {
            if uuid == Self.heartRateMeasurementUUID {
                guard let parsed = StandardHeartRate.parse(bytes) else { return }
                let cleanHr = HelioStrapBleClassifier.sanitizeLiveHr(bpm: parsed.hr, contact: parsed.contact)
                let cleanRr = parsed.contact == .supportedNotDetected
                    ? []
                    : HelioStrapBleClassifier.filterValidRrIntervals(parsed.rr)
                if cleanHr != nil {
                    self.lastHrReceivedAt = now
                    self.staleHrNotified = false
                }
                self.onLiveHeartRate?(cleanHr, cleanRr, parsed.contact, now)
            } else if uuid == Self.batteryLevelUUID, let pct = bytes.first {
                let clamped = min(max(Int(pct), 0), 100)
                self.onBatteryPercent?(clamped)
            } else if uuid == Self.disModelNumberUUID
                        || uuid == Self.disFirmwareRevUUID
                        || uuid == Self.disHardwareRevUUID
                        || uuid == Self.disManufacturerUUID {
                let text = String(bytes: bytes, encoding: .utf8)?
                    .trimmingCharacters(in: CharacterSet.controlCharacters.union(.whitespacesAndNewlines))
                guard let text, !text.isEmpty else { return }
                if uuid == Self.disModelNumberUUID { self.currentModelNumber = text }
                if uuid == Self.disFirmwareRevUUID { self.currentFirmwareRev = text }
                if uuid == Self.disHardwareRevUUID { self.currentHardwareRev = text }
                if uuid == Self.disManufacturerUUID { self.currentManufacturer = text }
                self.onHardwareMetadata?(
                    self.currentModelNumber,
                    self.currentFirmwareRev,
                    self.currentHardwareRev,
                    self.currentManufacturer
                )
            }
        }
    }
}
