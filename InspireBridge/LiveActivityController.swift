import ActivityKit
import Foundation

/// Lock screen + Dynamic Island for the running ride.
final class LiveActivityController {
    private var activity: Activity<RideAttributes>?
    private var lastUpdate = Date.distantPast

    init() {
        // An activity from an earlier run (app closed by iOS or force-quit mid-ride)
        // is no longer referenced by `activity`, so it would never be ended. Clean up.
        Task { await Self.endAll(state: nil) }
    }

    func start(at date: Date, state: RideAttributes.ContentState) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        activity = try? Activity.request(attributes: RideAttributes(startDate: date),
                                         content: .init(state: state, staleDate: nil))
    }

    /// Throttled to one update every 2 seconds.
    func update(_ state: RideAttributes.ContentState) {
        guard let activity, Date().timeIntervalSince(lastUpdate) >= 2 else { return }
        lastUpdate = Date()
        Task { await activity.update(.init(state: state, staleDate: nil)) }
    }

    /// Ends the ride's activity and removes it from the lock screen right away.
    func end(_ state: RideAttributes.ContentState) {
        activity = nil
        Task { await Self.endAll(state: state) }
    }

    /// Ends every activity this app owns, including ones from earlier runs.
    /// `.immediate` removes them at once; `.default` would leave them on the
    /// lock screen for up to 4 hours.
    private static func endAll(state: RideAttributes.ContentState?) async {
        for activity in Activity<RideAttributes>.activities {
            let content = state.map { ActivityContent(state: $0, staleDate: nil) }
            await activity.end(content, dismissalPolicy: .immediate)
        }
    }
}
