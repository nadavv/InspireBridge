import CoreBluetooth
import Foundation

/// What gets broadcast to Zwift / MyWhoosh.
struct BroadcastData {
    var speedKmh: Double
    var cadence: Int
    var resistance: Int
    var watts: Int
    var crankRevolutions: UInt16
    var lastCrankEventTime: UInt16  // 1/1024 s
}

/// Advertises a standard FTMS indoor bike (0x1826) plus Cycling Power (0x1818).
/// Packet layouts follow qdomyos-zwift `src/ios/virtualbike_zwift.swift` (GPL-3.0).
/// Read-only: control point requests are acknowledged as successful but do not
/// change the bike, because the Inspire resistance protocol is unknown.
final class FTMSPeripheral: NSObject {
    static let advertisedName = "Inspire QZ"

    private let ftmsService = CBUUID(string: "1826")
    private let ftmsFeature = CBUUID(string: "2ACC")
    private let indoorBikeData = CBUUID(string: "2AD2")
    private let trainingStatus = CBUUID(string: "2AD3")
    private let resistanceRange = CBUUID(string: "2AD6")
    private let controlPoint = CBUUID(string: "2AD9")
    private let machineStatus = CBUUID(string: "2ADA")

    private let powerService = CBUUID(string: "1818")
    private let powerMeasurement = CBUUID(string: "2A63")
    private let powerFeature = CBUUID(string: "2A65")
    private let sensorLocation = CBUUID(string: "2A5D")

    /// Called once a second to get the current values.
    var dataProvider: (() -> BroadcastData)?
    /// Reports whether any app is subscribed.
    var onSubscribersChanged: ((Bool) -> Void)?

    private var manager: CBPeripheralManager!
    private var indoorBikeChar: CBMutableCharacteristic!
    private var controlPointChar: CBMutableCharacteristic!
    private var powerMeasurementChar: CBMutableCharacteristic!
    private var subscribers = Set<UUID>()
    private var timer: Timer?
    private var servicesAdded = 0

    override init() {
        super.init()
        manager = CBPeripheralManager(delegate: self, queue: .main)
    }

    private func setUpServices() {
        manager.removeAllServices()
        servicesAdded = 0

        let feature = CBMutableCharacteristic(type: ftmsFeature, properties: [.read],
                                              value: Data([0x83, 0x14, 0x00, 0x00, 0x0c, 0xe0, 0x00, 0x00]),
                                              permissions: [.readable])
        let range = CBMutableCharacteristic(type: resistanceRange, properties: [.read],
                                            value: Data([0x0A, 0x00, 0x96, 0x00, 0x0A, 0x00]),
                                            permissions: [.readable])
        controlPointChar = CBMutableCharacteristic(type: controlPoint, properties: [.indicate, .notify, .write],
                                                   value: nil, permissions: [.writeable])
        indoorBikeChar = CBMutableCharacteristic(type: indoorBikeData, properties: [.notify, .read],
                                                 value: nil, permissions: [.readable])
        let status = CBMutableCharacteristic(type: machineStatus, properties: [.notify],
                                             value: nil, permissions: [.readable])
        let training = CBMutableCharacteristic(type: trainingStatus, properties: [.read],
                                               value: Data([0x00, 0x01]), permissions: [.readable])
        let ftms = CBMutableService(type: ftmsService, primary: true)
        ftms.characteristics = [feature, range, controlPointChar, indoorBikeChar, status, training]

        // Cycling Power feature: bit 3 = crank revolution data supported.
        let pFeature = CBMutableCharacteristic(type: powerFeature, properties: [.read],
                                               value: Data([0x08, 0x00, 0x00, 0x00]), permissions: [.readable])
        let location = CBMutableCharacteristic(type: sensorLocation, properties: [.read],
                                               value: Data([0x0D]), permissions: [.readable])
        powerMeasurementChar = CBMutableCharacteristic(type: powerMeasurement, properties: [.notify, .read],
                                                       value: nil, permissions: [.readable])
        let power = CBMutableService(type: powerService, primary: true)
        power.characteristics = [pFeature, location, powerMeasurementChar]

        manager.add(ftms)
        manager.add(power)
    }

    // MARK: Packets

    /// FTMS Indoor Bike Data: flags 0x0064 = speed, cadence, resistance, power.
    static func indoorBikePacket(_ d: BroadcastData) -> Data {
        let speed = UInt16(clamping: Int((d.speedKmh * 100).rounded()))
        let cadence = UInt16(clamping: d.cadence * 2)  // 0.5 rpm resolution
        let resistance = Int16(clamping: d.resistance)
        let watts = Int16(clamping: d.watts)
        var bytes: [UInt8] = [0x64, 0x00]
        bytes += le(speed) + le(cadence) + le(UInt16(bitPattern: resistance)) + le(UInt16(bitPattern: watts))
        return Data(bytes)
    }

    /// Cycling Power Measurement: flags 0x0020 = crank revolution data present.
    static func powerPacket(_ d: BroadcastData) -> Data {
        let watts = Int16(clamping: d.watts)
        var bytes: [UInt8] = [0x20, 0x00]
        bytes += le(UInt16(bitPattern: watts)) + le(d.crankRevolutions) + le(d.lastCrankEventTime)
        return Data(bytes)
    }

    private static func le(_ v: UInt16) -> [UInt8] {
        [UInt8(v & 0xFF), UInt8(v >> 8)]
    }

    private func sendUpdates() {
        guard !subscribers.isEmpty, let data = dataProvider?() else { return }
        manager.updateValue(Self.indoorBikePacket(data), for: indoorBikeChar, onSubscribedCentrals: nil)
        manager.updateValue(Self.powerPacket(data), for: powerMeasurementChar, onSubscribedCentrals: nil)
    }
}

extension FTMSPeripheral: CBPeripheralManagerDelegate {
    func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        if peripheral.state == .poweredOn {
            setUpServices()
        } else {
            subscribers.removeAll()
            onSubscribersChanged?(false)
        }
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didAdd service: CBService, error: Error?) {
        servicesAdded += 1
        guard servicesAdded == 2 else { return }
        peripheral.startAdvertising([
            CBAdvertisementDataLocalNameKey: Self.advertisedName,
            CBAdvertisementDataServiceUUIDsKey: [ftmsService, powerService],
        ])
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.sendUpdates()
        }
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral,
                           didSubscribeTo characteristic: CBCharacteristic) {
        subscribers.insert(central.identifier)
        onSubscribersChanged?(true)
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral,
                           didUnsubscribeFrom characteristic: CBCharacteristic) {
        subscribers.remove(central.identifier)
        onSubscribersChanged?(!subscribers.isEmpty)
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveRead request: CBATTRequest) {
        guard let data = dataProvider?() else {
            peripheral.respond(to: request, withResult: .unlikelyError)
            return
        }
        if request.characteristic.uuid == indoorBikeData {
            request.value = Self.indoorBikePacket(data)
        } else if request.characteristic.uuid == powerMeasurement {
            request.value = Self.powerPacket(data)
        } else {
            peripheral.respond(to: request, withResult: .attributeNotFound)
            return
        }
        peripheral.respond(to: request, withResult: .success)
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveWrite requests: [CBATTRequest]) {
        guard let first = requests.first else { return }
        peripheral.respond(to: first, withResult: .success)
        for request in requests where request.characteristic.uuid == controlPoint {
            guard let opcode = request.value?.first else { continue }
            // Response code 0x80, request opcode, result 0x01 = success.
            manager.updateValue(Data([0x80, opcode, 0x01]), for: controlPointChar, onSubscribedCentrals: nil)
        }
    }
}
