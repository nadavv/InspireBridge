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
        /// When the app sent this state. If the app stops updating (for example it was
        /// closed mid-ride), the widget freezes the ride time here instead of counting on.
        var updatedAt: Date
        /// Set when the ride is over; the widget then shows a fixed total time.
        var endDate: Date?
    }

    var startDate: Date
}
