import XCTest
@testable import InspireBridge

final class InspireProtocolTests: XCTestCase {
    func testParsesCadenceAndResistance() {
        let packet = Data([0x00, 0x00, 0x00, 0x5A, 0x00, 0x00, 0x14, 0x00])
        XCTAssertEqual(InspireProtocol.parse(packet), InspireSample(cadence: 90, resistance: 20))
    }

    func testRejectsWrongLength() {
        XCTAssertNil(InspireProtocol.parse(Data([0x01, 0x02, 0x03])))
        XCTAssertNil(InspireProtocol.parse(Data(repeating: 0, count: 9)))
    }

    func testNameFilter() {
        XCTAssertTrue(InspireProtocol.isInspireName("IC123456"))
        XCTAssertTrue(InspireProtocol.isInspireName("ic123456"))
        XCTAssertFalse(InspireProtocol.isInspireName("IC12345"))
        XCTAssertFalse(InspireProtocol.isInspireName("ICONBIKE1"))
        XCTAssertFalse(InspireProtocol.isInspireName(nil))
    }

    // Expected values computed from the qdomyos-zwift C++ formula.
    func testWatts() {
        XCTAssertEqual(InspireProtocol.watts(cadence: 0, resistance: 20), 0)
        XCTAssertEqual(InspireProtocol.watts(cadence: 90, resistance: 20), 147)
        XCTAssertEqual(InspireProtocol.watts(cadence: 89, resistance: 20), 165)
        XCTAssertEqual(InspireProtocol.watts(cadence: 60, resistance: 10), 34)
    }

    func testSpeedAndKcal() {
        XCTAssertEqual(InspireProtocol.speedKmh(cadence: 90), 33.7478598, accuracy: 0.0001)
        XCTAssertEqual(InspireProtocol.kcal(watts: 147, weightKg: 75, deltaMs: 1000), 0.18038125, accuracy: 0.000001)
    }
}
