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
                        Text(timerInterval: context.attributes.startDate...Date.distantFuture, countsDown: false)
                            .monospacedDigit()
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
                Text(timerInterval: context.attributes.startDate...Date.distantFuture, countsDown: false)
                    .monospacedDigit()
                    .font(.headline)
                Text(String(format: "%.2f km", context.state.distanceKm)).font(.caption)
            }
        }
        .foregroundStyle(.white)
        .padding()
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
