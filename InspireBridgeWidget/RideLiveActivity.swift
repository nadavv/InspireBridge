import ActivityKit
import SwiftUI
import WidgetKit

@main
struct InspireBridgeWidgetBundle: WidgetBundle {
    var body: some Widget {
        RideLiveActivity()
    }
}

struct RideLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RideAttributes.self) { context in
            LockScreenView(context: context)
                .activityBackgroundTint(Color.black.opacity(0.6))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Metric(value: "\(context.state.watts)", unit: "W")
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Metric(value: "\(context.state.cadence)", unit: "rpm")
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack {
                        Text("Res \(context.state.resistance)")
                        Spacer()
                        RideTimeText(context: context)
                        Spacer()
                        Text(String(format: "%.2f km", context.state.distanceKm))
                    }
                    .font(.subheadline)
                }
            } compactLeading: {
                Text("\(context.state.watts)W").monospacedDigit()
            } compactTrailing: {
                Text("\(context.state.cadence)").monospacedDigit()
            } minimal: {
                Text("\(context.state.watts)").monospacedDigit()
            }
        }
    }
}

private struct LockScreenView: View {
    let context: ActivityViewContext<RideAttributes>

    var body: some View {
        HStack {
            Metric(value: "\(context.state.watts)", unit: "W")
            Spacer()
            Metric(value: "\(context.state.cadence)", unit: "rpm")
            Spacer()
            Metric(value: "\(context.state.resistance)", unit: "res")
            Spacer()
            VStack(alignment: .trailing) {
                RideTimeText(context: context)
                    .font(.headline)
                Text(String(format: "%.2f km", context.state.distanceKm)).font(.caption)
            }
        }
        .foregroundStyle(.white)
        .padding()
    }
}

/// Ride time. iOS draws a live timer itself while the ride runs; once the ride has
/// ended, or the app stopped sending updates (stale), it shows a fixed time instead
/// so the lock screen never shows a clock that keeps counting after the ride.
private struct RideTimeText: View {
    let context: ActivityViewContext<RideAttributes>

    var body: some View {
        let start = context.attributes.startDate
        if let end = context.state.endDate ?? (context.isStale ? context.state.updatedAt : nil) {
            let seconds = max(0, Int(end.timeIntervalSince(start)))
            Text(seconds >= 3600
                 ? String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
                 : String(format: "%d:%02d", seconds / 60, seconds % 60))
                .monospacedDigit()
        } else {
            Text(timerInterval: start...Date.distantFuture, countsDown: false)
                .monospacedDigit()
        }
    }
}

private struct Metric: View {
    let value: String
    let unit: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 2) {
            Text(value).font(.title2.bold()).monospacedDigit()
            Text(unit).font(.caption).foregroundStyle(.secondary)
        }
    }
}
