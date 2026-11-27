import ActivityKit
import Foundation

/// Shared between the app and the widget extension (Live Activity / Dynamic Island).
struct RideAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var watts: Int
        var cadence: Int
        var resistance: Int
        var speedKmh: Double
        var distanceKm: Double
    }

    var startDate: Date
}
