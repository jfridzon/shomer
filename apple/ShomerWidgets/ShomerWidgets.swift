import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

@main
struct ShomerWidgetsBundle: WidgetBundle {
    var body: some Widget {
        TodayLimitsWidget()
        FocusControlWidget()
        FocusLiveActivityWidget()
        SessionLiveActivityWidget()
    }
}

// MARK: - Timeline

struct ShomerEntry: TimelineEntry {
    let date: Date
    let snapshot: ShomerSnapshot?
}

struct ShomerProvider: TimelineProvider {
    func placeholder(in context: Context) -> ShomerEntry {
        ShomerEntry(date: .now, snapshot: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (ShomerEntry) -> Void) {
        let snap = ShomerAppGroup.read(ShomerSnapshot.self, filename: "snapshot.json")
        completion(ShomerEntry(date: .now, snapshot: snap))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ShomerEntry>) -> Void) {
        let snap = ShomerAppGroup.read(ShomerSnapshot.self, filename: "snapshot.json")
        let entry = ShomerEntry(date: .now, snapshot: snap)
        let next = Calendar.current.date(byAdding: .minute, value: 15, to: .now) ?? .now.addingTimeInterval(900)
        completion(Timeline(entries: [entry], policy: .after(next)))
    }
}

struct TodayLimitsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "shomer.today", provider: ShomerProvider()) { entry in
            TodayWidgetView(entry: entry)
                .containerBackground(for: .widget) { Color(uiColor: .systemBackground) }
        }
        .configurationDisplayName("Shomer Limits")
        .description("See remaining daily time on your Mac.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular])
    }
}

struct TodayWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: ShomerEntry

    var body: some View {
        if let snap = entry.snapshot {
            switch family {
            case .accessoryCircular:
                let applying = snap.state.limits.filter(\.applies)
                let tot = applying.reduce(0.0) { $0 + $1.allowedSec }
                let left = applying.reduce(0.0) { $0 + $1.leftSec }
                let pct = tot > 0 ? left / tot : 1
                Gauge(value: pct) {
                    Image(systemName: snap.state.focus != nil ? "lock.fill" : "clock")
                }
                .gaugeStyle(.accessoryCircular)
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 2) {
                    Text(snap.state.focus != nil ? "Focus on" : snap.config.deviceName)
                        .font(.caption.bold())
                    ForEach(snap.state.limits.prefix(2)) { lim in
                        HStack {
                            Text(lim.name).lineLimit(1)
                            Spacer()
                            Text(lim.status == "off" ? "Done" : ShomerFormat.hm(lim.leftSec / 60))
                                .monospacedDigit()
                        }
                        .font(.caption2)
                    }
                }
            default:
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 6) {
                        ShomerMarkView(isOpen: snap.state.focus == nil && snap.config.commitment.level == "off", animatedHeadroom: false)
                            .frame(height: 16)
                        Text(snap.config.deviceName)
                            .font(.caption.bold())
                            .lineLimit(1)
                        Spacer()
                        if snap.state.focus != nil {
                            Text("Focus")
                                .font(.caption2.bold())
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(ShomerColors.accent.opacity(0.16), in: Capsule())
                                .foregroundStyle(ShomerColors.accent)
                        }
                    }

                    if snap.state.limits.isEmpty {
                        Text("No limits").font(.caption).foregroundStyle(.secondary)
                    } else {
                        ForEach(snap.state.limits.prefix(family == .systemSmall ? 2 : 3)) { lim in
                            VStack(alignment: .leading, spacing: 3) {
                                HStack {
                                    Text(lim.name).font(.caption.weight(.semibold)).lineLimit(1)
                                    Spacer()
                                    Text(lim.status == "off" ? "Blocked" : ShomerFormat.hm(lim.leftSec / 60))
                                        .font(.caption2.weight(.semibold)).monospacedDigit()
                                        .foregroundStyle(lim.status == "low" ? ShomerColors.warn : .secondary)
                                }
                                ProgressView(value: lim.allowedSec > 0 ? min(1, lim.usedSec / lim.allowedSec) : 0)
                                    .tint(ShomerColors.barColor(status: lim.status))
                            }
                        }
                    }

                    Spacer(minLength: 0)

                    if family == .systemMedium && snap.state.focus == nil {
                        Button(intent: StartFocusIntent(minutes: 25)) {
                            Label("Focus 25m", systemImage: "scope")
                                .font(.caption.weight(.semibold))
                        }
                        .buttonStyle(.bordered)
                        .tint(ShomerColors.accent)
                    }
                }
            }
        } else {
            VStack(spacing: 6) {
                ShomerMarkView(isOpen: false, animatedHeadroom: false).frame(height: 24)
                Text("Pair in Shomer").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Control Center Widget

struct FocusControlWidget: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "shomer.control.focus") {
            ControlWidgetButton(action: StartFocusIntent(minutes: 25)) {
                Label("Focus 25m", systemImage: "scope")
            }
        }
        .displayName("Focus on Mac")
        .description("Start a 25-minute Focus session on your Mac.")
    }
}

// MARK: - Focus Live Activity

struct FocusLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: FocusActivityAttributes.self) { context in
            HStack(alignment: .center, spacing: 12) {
                ShomerMarkView(isOpen: context.isStale, animatedHeadroom: false)
                    .frame(height: 30)
                    .foregroundStyle(ShomerColors.accent)

                VStack(alignment: .leading, spacing: 1) {
                    Text(context.isStale ? "Focus ended" : "Focus")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text("\(context.state.limitCount) \(context.state.limitCount == 1 ? "limit" : "limits") · \(context.state.deviceName)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 16)

                if context.isStale {
                    Text("0:00")
                        .font(.system(.title3, design: .rounded).weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                } else {
                    Text(timerInterval: context.attributes.startedAt...context.state.endDate, countsDown: true)
                        .font(.system(.title3, design: .rounded).weight(.semibold))
                        .monospacedDigit()
                        .multilineTextAlignment(.trailing)
                        .foregroundStyle(.primary)
                        .frame(minWidth: 56, alignment: .trailing)
                }
            }
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .activityBackgroundTint(Color.black.opacity(0.68))
            .activitySystemActionForegroundColor(ShomerColors.accent)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(alignment: .center, spacing: 8) {
                        ShomerMarkView(isOpen: context.isStale, animatedHeadroom: false)
                            .frame(height: 24)
                            .foregroundStyle(ShomerColors.accent)
                        VStack(alignment: .leading, spacing: 0) {
                            Text("Focus").font(.subheadline.weight(.semibold))
                            Text(context.state.deviceName).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if context.isStale {
                        Text("Done")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                    } else {
                        Text(timerInterval: context.attributes.startedAt...context.state.endDate, countsDown: true)
                            .font(.system(.title3, design: .rounded).weight(.semibold))
                            .monospacedDigit()
                            .multilineTextAlignment(.trailing)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text("\(context.state.limitCount) limited sites blocked")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            } compactLeading: {
                ShomerMarkView(isOpen: false, animatedHeadroom: false)
                    .frame(height: 15)
                    .foregroundStyle(ShomerColors.accent)
            } compactTrailing: {
                if context.isStale {
                    Image(systemName: "checkmark")
                        .font(.caption2.bold())
                        .foregroundStyle(ShomerColors.ok)
                } else {
                    Text(timerInterval: context.attributes.startedAt...context.state.endDate, countsDown: true)
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .multilineTextAlignment(.trailing)
                        .frame(width: 44, alignment: .trailing)
                }
            } minimal: {
                ShomerMarkView(isOpen: false, animatedHeadroom: false)
                    .frame(height: 14)
                    .foregroundStyle(ShomerColors.accent)
            }
        }
    }
}

// MARK: - Live timer ("time yourself")

/// Time used of the limit in front of you on the Mac, ticking, and today's entertainment total. One slim row on the
/// Lock Screen; a ring and the stopwatch in the Dynamic Island. iPhone Live Activities also show in the Mac's menu
/// bar (macOS 26), so this stays narrow there too.
struct SessionLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: SessionActivityAttributes.self) { context in
            let st = context.state
            let live = st.counting && !context.isStale
            HStack(alignment: .center, spacing: 12) {
                SessionRing(state: st, live: live, stale: context.isStale)
                    .frame(width: 34, height: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text(st.name)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    HStack(spacing: 4) {
                        Text(context.isStale ? "Open Shomer to refresh" : live ? "Today" : "Paused · today")
                        if !context.isStale {
                            EntertainmentText(state: st, live: live)
                        }
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                }
                Spacer(minLength: 8)
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    UsedText(state: st, live: live)
                        .font(.system(.title3, design: .rounded).weight(.semibold))
                        .foregroundStyle(context.isStale ? .secondary : st.isLow ? ShomerColors.warn : .primary)
                        .frame(width: 78, alignment: .trailing)
                    Text("/ " + ShomerFormat.limitShort(st.allowedSec))
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .activityBackgroundTint(Color.black.opacity(0.68))
            .activitySystemActionForegroundColor(ShomerColors.accent)
        } dynamicIsland: { context in
            let st = context.state
            let live = st.counting && !context.isStale
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 8) {
                        SessionRing(state: st, live: live, stale: context.isStale).frame(width: 26, height: 26)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(st.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                            if st.group != st.name {
                                Text(st.group).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        UsedText(state: st, live: live)
                            .font(.system(.title3, design: .rounded).weight(.semibold))
                            .foregroundStyle(st.isLow ? ShomerColors.warn : .primary)
                            .frame(width: 74, alignment: .trailing)
                        Text("/ " + ShomerFormat.limitShort(st.allowedSec)).font(.caption).foregroundStyle(.secondary)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack(spacing: 4) {
                        Text("Entertainment today")
                        EntertainmentText(state: st, live: live)
                        Spacer()
                        Text(context.attributes.deviceName)
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }
            } compactLeading: {
                SessionRing(state: st, live: live, stale: context.isStale).frame(width: 18, height: 18)
            } compactTrailing: {
                UsedText(state: st, live: live)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(st.isLow ? ShomerColors.warn : .primary)
                    .frame(width: 50, alignment: .trailing)
            } minimal: {
                SessionRing(state: st, live: live, stale: context.isStale).frame(width: 18, height: 18)
            }
        }
    }
}

/// The stopwatch: ticks while time counts, stands still when paused.
private struct UsedText: View {
    let state: SessionActivityAttributes.ContentState
    let live: Bool
    var body: some View {
        if live && state.limitEnd > Date() {
            Text(timerInterval: state.usedStart...state.limitEnd, countsDown: false)
                .monospacedDigit()
                .multilineTextAlignment(.trailing)
        } else {
            Text(ShomerFormat.stopwatch(state.usedSec)).monospacedDigit()
        }
    }
}

private struct EntertainmentText: View {
    let state: SessionActivityAttributes.ContentState
    let live: Bool
    var body: some View {
        if live {
            Text(timerInterval: state.entertainmentStart...state.entertainmentStart.addingTimeInterval(86_400), countsDown: false)
                .monospacedDigit()
        } else {
            Text(ShomerFormat.stopwatch(state.entertainmentSec)).monospacedDigit()
        }
    }
}

/// How much of the limit is gone, as a ring that fills on its own while the time counts.
private struct SessionRing: View {
    let state: SessionActivityAttributes.ContentState
    let live: Bool
    let stale: Bool
    var body: some View {
        let tint = stale ? Color.secondary : state.isLow ? ShomerColors.warn : ShomerColors.accentBright
        Group {
            if live && state.limitEnd > Date() {
                ProgressView(timerInterval: state.usedStart...state.limitEnd, countsDown: false, label: { EmptyView() }, currentValueLabel: { EmptyView() })
            } else {
                ProgressView(value: state.allowedSec > 0 ? min(1, state.usedSec / state.allowedSec) : 0)
            }
        }
        .progressViewStyle(.circular)
        .tint(tint)
    }
}
