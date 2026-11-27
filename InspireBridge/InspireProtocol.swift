import CoreBluetooth
import Foundation

/// One decoded notification from the Inspire bike.
struct InspireSample: Equatable {
    let cadence: Int     // RPM
    let resistance: Int  // level 1...40
}

/// Inspire bike proprietary BLE protocol (read-only).
/// Ported from qdomyos-zwift `src/devices/inspirebike/inspirebike.cpp` (GPL-3.0).
enum InspireProtocol {
    static let serviceUUID = CBUUID(string: "7ee7e1fa-6fd8-4cbd-b648-a2cdcfa4e7f4")
    static let notifyUUID = CBUUID(string: "7ee72ad1-6fd8-4cbd-b648-a2cdcfa4e7f4")
    static let maxResistance = 40

    /// The bike advertises an 8-character name starting with "IC".
    static func isInspireName(_ name: String?) -> Bool {
        guard let upper = name?.uppercased() else { return false }
        return upper.hasPrefix("IC") && upper.count == 8
    }

    /// Only 8-byte packets carry metrics: byte 3 = cadence, byte 6 = resistance.
    /// The other bytes are not decoded.
    static func parse(_ data: Data) -> InspireSample? {
        guard data.count == 8 else { return nil }
        let bytes = [UInt8](data)
        return InspireSample(cadence: Int(bytes[3]), resistance: Int(bytes[6]))
    }

    /// Estimated speed in km/h from cadence.
    static func speedKmh(cadence: Int) -> Double {
        0.37497622 * Double(cadence)
    }

    /// Estimated power in watts (default qdomyos-zwift formula, see issue #62).
    static func watts(cadence: Int, resistance: Int) -> Int {
        if cadence == 0 { return 0 }
        let k = cadence < 90 ? 0.095 : 0.088
        let w = 3.59 * exp(0.0217 * Double(cadence)) * exp(k * Double(resistance))
        return Int(min(w, Double(UInt16.max)))
    }

    /// Calories burned over `deltaMs` milliseconds at `watts`.
    static func kcal(watts: Int, weightKg: Double, deltaMs: Double) -> Double {
        if watts == 0 { return 0 }
        return (((0.048 * Double(watts) + 1.19) * weightKg * 3.5) / 200.0) / (60000.0 / deltaMs)
    }
}
