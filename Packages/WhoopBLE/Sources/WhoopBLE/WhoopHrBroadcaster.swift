import Foundation
import CoreBluetooth
import Combine

/// Re-broadcasts Improving's live heart rate back OUT as a standard Bluetooth SIG Heart Rate
/// peripheral (`0x180D` Heart Rate Service / `0x2A37` Heart Rate Measurement), so gym treadmills,
/// Zwift, Peloton, cycling computers, or external fitness apps can read live HR directly from the iPhone.
///
/// Works with WHOOP 4.0, WHOOP 5.0 / MG (even when strap firmware rejects native broadcast), and
/// Amazfit Helio Strap. Completely local, opt-in (off by default), and isolated in its own
/// `CBPeripheralManager` so it never interferes with central BLE scanning, bonding, or history offload.
@MainActor
public final class WhoopHrBroadcaster: NSObject, ObservableObject {

    public static let shared = WhoopHrBroadcaster()
    public static let defaultsKey = "improving_phone_ble_hr_broadcaster_v1"

    public static var isEnabledByDefaultStore: Bool {
        UserDefaults.standard.bool(forKey: defaultsKey)
    }

    private static let heartRateServiceUUID = CBUUID(string: "180D")
    private static let heartRateMeasurementUUID = CBUUID(string: "2A37")

    @Published public private(set) var isAdvertising: Bool = false
    @Published public private(set) var subscriberCount: Int = 0
    @Published public private(set) var statusNote: String? = nil

    private var manager: CBPeripheralManager?
    private var hrCharacteristic: CBMutableCharacteristic?
    private var wantAdvertising: Bool = false
    private var lastBpm: Int? = nil

    public var onLog: ((String) -> Void)?

    public override init() {
        super.init()
    }

    /// Start advertising the standard `0x180D` BLE Heart Rate Service. Lazy-initializes `CBPeripheralManager`
    /// only on explicit user opt-in so Bluetooth peripheral permissions are never requested unexpectedly.
    public func start() {
        wantAdvertising = true
        statusNote = nil
        if manager == nil {
            manager = CBPeripheralManager(delegate: self, queue: nil)
        } else if manager?.state == .poweredOn {
            beginAdvertising()
        }
    }

    /// Stop advertising and release the `CBPeripheralManager` completely.
    public func stop() {
        wantAdvertising = false
        lastBpm = nil
        subscriberCount = 0
        isAdvertising = false
        statusNote = nil
        if let manager, manager.state == .poweredOn {
            if manager.isAdvertising { manager.stopAdvertising() }
            manager.removeAllServices()
        }
        manager = nil
        hrCharacteristic = nil
    }

    /// Feed a live HR reading (bpm) to all subscribed BLE centrals. Drops non-physiological readings.
    public func update(heartRate bpm: Int?) {
        guard wantAdvertising, let bpm, (25...255).contains(bpm) else { return }
        lastBpm = bpm
        notify(bpm: bpm)
    }

    private func notify(bpm: Int) {
        guard let manager, let hrCharacteristic, manager.state == .poweredOn else { return }
        let payload = Data(Self.measurement(bpm: bpm))
        _ = manager.updateValue(payload, for: hrCharacteristic, onSubscribedCentrals: nil)
    }

    /// Pure Bluetooth SIG Heart Rate Measurement (`0x2A37`) payload encoder (unit-tested without hardware).
    /// - `flags bit 0 = 0`: 8-bit HR value for `bpm < 256`
    /// - `flags bit 0 = 1`: 16-bit little-endian HR value for `bpm >= 256`
    public nonisolated static func measurement(bpm: Int) -> [UInt8] {
        let clamped = max(0, min(bpm, 0xFFFF))
        if clamped < 256 {
            return [0x00, UInt8(clamped)]
        } else {
            return [0x01, UInt8(clamped & 0xFF), UInt8((clamped >> 8) & 0xFF)]
        }
    }

    private func beginAdvertising() {
        guard let manager, manager.state == .poweredOn, wantAdvertising else { return }

        if hrCharacteristic == nil {
            let characteristic = CBMutableCharacteristic(
                type: Self.heartRateMeasurementUUID,
                properties: [.notify],
                value: nil,
                permissions: [.readable]
            )
            let service = CBMutableService(type: Self.heartRateServiceUUID, primary: true)
            service.characteristics = [characteristic]
            manager.removeAllServices()
            manager.add(service)
            hrCharacteristic = characteristic
            onLog?("Emisor BLE iPhone (0x180D): servicio FC publicado")
        }

        if !manager.isAdvertising {
            manager.startAdvertising([
                CBAdvertisementDataServiceUUIDsKey: [Self.heartRateServiceUUID],
                CBAdvertisementDataLocalNameKey: "Improving HR",
            ])
            onLog?("Emisor BLE iPhone (0x180D): anunciando FC en directo («Improving HR»)")
        }
        isAdvertising = true
        statusNote = nil
    }
}

extension WhoopHrBroadcaster: @preconcurrency CBPeripheralManagerDelegate {
    public func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        switch peripheral.state {
        case .poweredOn:
            if wantAdvertising { beginAdvertising() }
        case .poweredOff:
            isAdvertising = false
            subscriberCount = 0
            statusNote = "Bluetooth apagado. Actívalo para re-emitir tu FC."
            onLog?("Emisor BLE iPhone: Bluetooth apagado")
        case .unauthorized:
            isAdvertising = false
            subscriberCount = 0
            statusNote = "Activa el permiso de Bluetooth para re-emitir tu FC desde el iPhone."
            onLog?("Emisor BLE iPhone: permiso de Bluetooth denegado")
        case .unsupported:
            isAdvertising = false
            subscriberCount = 0
            statusNote = "Este dispositivo no admite modo periférico BLE."
            onLog?("Emisor BLE iPhone: modo periférico BLE no compatible")
        default:
            isAdvertising = false
        }
    }

    public func peripheralManager(
        _ peripheral: CBPeripheralManager,
        central: CBCentral,
        didSubscribeTo characteristic: CBCharacteristic
    ) {
        guard characteristic.uuid == Self.heartRateMeasurementUUID else { return }
        subscriberCount += 1
        onLog?("Emisor BLE iPhone: receptor conectado (\(subscriberCount) activo\(subscriberCount == 1 ? "" : "s"))")
        if let bpm = lastBpm { notify(bpm: bpm) }
    }

    public func peripheralManager(
        _ peripheral: CBPeripheralManager,
        central: CBCentral,
        didUnsubscribeFrom characteristic: CBCharacteristic
    ) {
        guard characteristic.uuid == Self.heartRateMeasurementUUID else { return }
        subscriberCount = max(0, subscriberCount - 1)
    }

    public func peripheralManagerIsReady(toUpdateSubscribers peripheral: CBPeripheralManager) {
        if let bpm = lastBpm { notify(bpm: bpm) }
    }
}
