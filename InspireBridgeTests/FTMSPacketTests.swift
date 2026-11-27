import XCTest
@testable import InspireBridge

final class FTMSPacketTests: XCTestCase {
    private let data = BroadcastData(speedKmh: 33.75, cadence: 90, resistance: 20, watts: 147,
                                     crankRevolutions: 0x0102, lastCrankEventTime: 0x0304)

    func testIndoorBikeData() {
        // flags 0x0064, speed 3375 (0x0D2F), cadence 180 (0x00B4), resistance 20, power 147 (0x0093)
        XCTAssertEqual([UInt8](FTMSPeripheral.indoorBikePacket(data)),
                       [0x64, 0x00, 0x2F, 0x0D, 0xB4, 0x00, 0x14, 0x00, 0x93, 0x00])
    }

    func testCyclingPowerMeasurement() {
        XCTAssertEqual([UInt8](FTMSPeripheral.powerPacket(data)),
                       [0x20, 0x00, 0x93, 0x00, 0x02, 0x01, 0x04, 0x03])
    }
}
