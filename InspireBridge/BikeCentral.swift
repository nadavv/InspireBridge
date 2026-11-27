import CoreBluetooth
import Foundation

/// Finds the Inspire bike, connects, subscribes to its notify characteristic and
/// hands every decoded sample to `onSample`. Reconnects automatically.
final class BikeCentral: NSObject {
    enum State: Equatable {
        case bluetoothOff
        case searching
        case connecting(String)
        case connected(String)
    }

    /// Every advertising device seen while scanning, for the diagnostics screen.
    struct NearbyDevice: Identifiable {
        let id: UUID
        let localName: String?
        let gapName: String?
        let services: [String]
        let rssi: Int
        let lastSeen: Date
    }

    var onState: ((State) -> Void)?
    var onSample: ((InspireSample) -> Void)?
    var onDiscovered: ((NearbyDevice) -> Void)?

    private var central: CBCentralManager!
    private var bike: CBPeripheral?

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: .main)
    }

    private func startScan() {
        bike = nil
        onState?(.searching)
        // The bike does not advertise its custom service UUID reliably, so scan for
        // everything and filter on the name, like qdomyos-zwift does.
        // Allow duplicates: the name can arrive in a later scan response, and without
        // duplicates iOS may report the bike only once, before its name is known.
        central.scanForPeripherals(withServices: nil,
                                   options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
    }

    private func name(of peripheral: CBPeripheral) -> String {
        peripheral.name ?? "Inspire"
    }
}

extension BikeCentral: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if central.state == .poweredOn {
            startScan()
        } else {
            bike = nil
            onState?(.bluetoothOff)
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let localName = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        let services = (advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID]) ?? []
        onDiscovered?(NearbyDevice(id: peripheral.identifier, localName: localName, gapName: peripheral.name,
                                   services: services.map(\.uuidString), rssi: RSSI.intValue, lastSeen: Date()))

        let advertisedName = localName ?? peripheral.name
        guard bike == nil, InspireProtocol.isInspireName(advertisedName) else { return }
        central.stopScan()
        bike = peripheral
        peripheral.delegate = self
        onState?(.connecting(advertisedName ?? "Inspire"))
        central.connect(peripheral, options: nil)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        peripheral.discoverServices([InspireProtocol.serviceUUID])
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        startScan()
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        // Try the same bike again first; this also works while the app is in the background.
        onState?(.connecting(name(of: peripheral)))
        central.connect(peripheral, options: nil)
    }
}

extension BikeCentral: CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard let service = peripheral.services?.first(where: { $0.uuid == InspireProtocol.serviceUUID }) else {
            central.cancelPeripheralConnection(peripheral)
            return
        }
        peripheral.discoverCharacteristics([InspireProtocol.notifyUUID], for: service)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard let notify = service.characteristics?.first(where: { $0.uuid == InspireProtocol.notifyUUID }) else {
            central.cancelPeripheralConnection(peripheral)
            return
        }
        peripheral.setNotifyValue(true, for: notify)
        onState?(.connected(name(of: peripheral)))
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard characteristic.uuid == InspireProtocol.notifyUUID,
              let value = characteristic.value,
              let sample = InspireProtocol.parse(value) else { return }
        onSample?(sample)
    }
}
