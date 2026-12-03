import ActivityKit
import Foundation

/// Lock screen + Dynamic Island for the running ride.
final class LiveActivityController {
    /// If no update arrives for this long, iOS marks the activity stale and the
    /// widget stops its timer (see RideTimeText).
    static let staleAfter: TimeInterval = 120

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
                                         content: Self.content(state))
    }

    /// Throttled to one update every 2 seconds.
    func update(_ state: RideAttributes.ContentState) {
        guard let activity, Date().timeIntervalSince(lastUpdate) >= 2 else { return }
        lastUpdate = Date()
        Task { await activity.update(Self.content(state)) }
    }

    /// Ends the ride's activity and removes it from the lock screen right away.
    func end(_ state: RideAttributes.ContentState) {
        activity = nil
        Task { await Self.endAll(state: state) }
    }

    private static func content(_ state: RideAttributes.ContentState) -> ActivityContent<RideAttributes.ContentState> {
        ActivityContent(state: state, staleDate: state.updatedAt.addingTimeInterval(staleAfter))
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
