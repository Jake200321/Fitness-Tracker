// The Live Activity: live heart rate on the Dynamic Island and Lock Screen during a cardio session,
// coloured by Fitbit's zones.

import ActivityKit
import LineupDesign
import SwiftUI
import WidgetKit

@main
struct NeonLiftWidgets: WidgetBundle {
    var body: some Widget {
        LiveHeartWidget()
    }
}

struct LiveHeartWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LiveHeartAttributes.self) { context in
            LockScreenHeart(context: context)
                .activityBackgroundTint(Color(red: 0.08, green: 0.09, blue: 0.13).opacity(0.85))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let s = context.state
            let color = HeartLook.color(s, stale: context.isStale)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(context.isStale || !s.connected ? "Reconnecting" : s.zone.name, systemImage: "heart")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(color)
                        .lineLimit(1)
                        .padding(.leading, 6)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(timerInterval: context.attributes.startedAt...Date.distantFuture, countsDown: false)
                            .font(.system(size: 20, weight: .light)).monospacedDigit()
                            .multilineTextAlignment(.trailing)
                        Text(context.attributes.activity).font(.system(size: 13)).foregroundStyle(.white.opacity(0.88))
                    }
                    .padding(.trailing, 6)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack(alignment: .center, spacing: 14) {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(HeartLook.bpm(s, stale: context.isStale))
                                .font(.system(size: 48, weight: .thin)).monospacedDigit()
                                .foregroundStyle(color)
                                .contentTransition(.numericText())
                            Text("bpm").font(.system(size: 15)).foregroundStyle(.white.opacity(0.88))
                        }
                        .fixedSize()
                        VStack(alignment: .leading, spacing: 8) {
                            ZonePill(state: s, stale: context.isStale)
                            ZoneStrip(seconds: s.zoneSeconds).frame(height: 8)
                        }
                    }
                    .padding(.horizontal, 6)
                }
            } compactLeading: {
                Image(systemName: "heart").fontWeight(.semibold).foregroundStyle(color)
            } compactTrailing: {
                Text(HeartLook.bpm(s, stale: context.isStale))
                    .font(.system(size: 16, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(color)
                    .contentTransition(.numericText())
            } minimal: {
                Text(HeartLook.bpm(s, stale: context.isStale))
                    .font(.system(size: 13, weight: .bold)).monospacedDigit()
                    .minimumScaleFactor(0.7)
                    .foregroundStyle(color)
            }
            .keylineTint(color)
        }
    }
}

enum HeartLook {
    /// Zone colour, or silver when the reading is stale or the Fitbit has dropped out.
    static func color(_ s: LiveHeartAttributes.ContentState, stale: Bool) -> Color {
        Color(css: (stale || !s.connected) ? HeartZone.below.hex : s.zone.hex)
    }

    static func bpm(_ s: LiveHeartAttributes.ContentState, stale: Bool) -> String {
        (stale || !s.connected || s.bpm == 0) ? "—" : "\(s.bpm)"
    }
}

struct ZonePill: View {
    let state: LiveHeartAttributes.ContentState
    let stale: Bool

    var body: some View {
        let waiting = stale || !state.connected
        Text(waiting ? "Reconnecting" : state.zone.label)
            .font(.system(size: 13, weight: .semibold))
            .padding(.horizontal, 10).padding(.vertical, 2)
            .background(waiting ? Color.white.opacity(0.14) : Color(css: state.zone.hex), in: Capsule())
            .foregroundStyle(waiting ? Color.white : LineupColor.onSolid)
            .lineLimit(1)
    }
}

/// Time in each zone as one bar.
struct ZoneStrip: View {
    let seconds: [Double]

    var body: some View {
        let total = max(seconds.reduce(0, +), 1)
        GeometryReader { g in
            HStack(spacing: 2) {
                ForEach(HeartZone.allCases, id: \.self) { z in
                    let s = z.rawValue < seconds.count ? seconds[z.rawValue] : 0
                    if s > 0 {
                        Rectangle().fill(Color(css: z.hex)).frame(width: max(2, (g.size.width - 6) * s / total))
                    }
                }
                if seconds.reduce(0, +) == 0 { Rectangle().fill(Color.white.opacity(0.14)) }
            }
            .clipShape(Capsule())
        }
    }
}

struct LockScreenHeart: View {
    let context: ActivityViewContext<LiveHeartAttributes>

    var body: some View {
        let s = context.state
        let color = HeartLook.color(s, stale: context.isStale)
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(context.attributes.activity).font(.system(size: 17, weight: .semibold))
                    HStack(spacing: 4) {
                        Text(timerInterval: context.attributes.startedAt...Date.distantFuture, countsDown: false)
                            .monospacedDigit()
                        if s.average > 0 { Text("· avg \(s.average)") }
                    }
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.88))
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Image(systemName: "heart").font(.system(size: 18, weight: .semibold))
                        Text(HeartLook.bpm(s, stale: context.isStale))
                            .font(.system(size: 40, weight: .thin)).monospacedDigit()
                    }
                    .foregroundStyle(color)
                    Text(context.isStale || !s.connected ? "Reconnecting" : s.zone.name)
                        .font(.system(size: 13, weight: .semibold)).foregroundStyle(color)
                }
            }
            ZoneStrip(seconds: s.zoneSeconds).frame(height: 8)
        }
        .foregroundStyle(.white)
        .padding(16)
    }
}
