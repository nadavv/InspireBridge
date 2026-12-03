import XCTest
@testable import InspireBridge

@MainActor
final class RideModelTests: XCTestCase {
    private let pedalling = InspireSample(cadence: 90, resistance: 20)

    func testLiveValuesStayWhileDataKeepsComing() {
        let model = RideModel(connectHardware: false)
        let t0 = Date()
        model.ingest(pedalling, at: t0)
        model.checkForStaleData(at: t0.addingTimeInterval(2))
        XCTAssertEqual(model.watts, 147)
        XCTAssertEqual(model.cadence, 90)
    }

    // Regression: the last reading used to stay "live" (and be sent to Zwift) after the bike went quiet.
    func testLiveValuesDropToZeroWhenBikeStopsSending() {
        let model = RideModel(connectHardware: false)
        let t0 = Date()
        model.ingest(pedalling, at: t0)
        model.checkForStaleData(at: t0.addingTimeInterval(RideModel.dataTimeout + 1))
        XCTAssertEqual(model.watts, 0)
        XCTAssertEqual(model.cadence, 0)
        XCTAssertEqual(model.speedKmh, 0)
        XCTAssertEqual(model.resistance, 20, "the knob position is still valid")
    }
}
