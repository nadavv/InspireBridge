import ActivityKit
import Foundation

/// Lock screen + Dynamic Island for the running ride.
final class LiveActivityController {
    private var activity: Activity<RideAttributes>?
    private var lastUpdate = Date.distantPast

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

    func end(_ state: RideAttributes.ContentState) {
        guard let activity else { return }
        self.activity = nil
        Task { await activity.end(.init(state: state, staleDate: nil), dismissalPolicy: .default) }
    }
}
