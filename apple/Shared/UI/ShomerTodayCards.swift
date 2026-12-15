import SwiftUI

/// The limit in front of you right now, ticking like a stopwatch: "14:12 / 1h", what is left, and this sitting.
/// The same reading as the menu bar timer and the iPhone Live Activity.
public struct LiveNowCard: View {
    let snap: ShomerSnapshot
    let tracker: LiveTimerTracker
    let iconURL: (String) -> URL?
    var compact: Bool

    public init(snap: ShomerSnapshot, tracker: LiveTimerTracker, compact: Bool = false, iconURL: @escaping (String) -> URL?) {
        self.snap = snap
        self.tracker = tracker
        self.compact = compact
        self.iconURL = iconURL
    }

    public var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            if let r = tracker.current(at: ctx.date) {
                running(r)
            } else {
                idle
            }
        }
    }

    private func running(_ r: LiveTimerReading) -> some View {
        let site = snap.live?.session?.site ?? snap.live?.host ?? ""
        let tint = r.isLow ? ShomerColors.warn : ShomerColors.accent
        return VStack(alignment: .leading, spacing: compact ? 10 : 12) {
            HStack(spacing: 6) {
                Circle()
                    .fill(r.counting ? ShomerColors.ok : Color.secondary)
                    .frame(width: 8, height: 8)
                Text(r.counting ? "Counting now" : "Paused, you are idle")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if r.multiplier > 1.05 {
                    Text(String(format: "Pace %.1f×", r.multiplier))
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(ShomerColors.warn.opacity(0.14), in: Capsule())
                        .foregroundStyle(ShomerColors.warn)
                        .help("Long sittings use up time faster")
                }
            }

            HStack(alignment: .center, spacing: 12) {
                if !site.isEmpty {
                    SiteIconView(domain: site, url: iconURL(site), size: compact ? 26 : 30)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(r.name).font(.headline).lineLimit(1)
                    if r.group != r.name {
                        Text("inside \(r.group)").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(ShomerFormat.stopwatch(r.usedSec))
                        .font(.system(size: compact ? 28 : 34, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(r.isLow ? ShomerColors.warn : Color.primary)
                    Text("/ \(ShomerFormat.limitShort(r.allowedSec))")
                        .font(compact ? .callout : .title3)
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            }

            ProgressView(value: r.fraction).tint(tint)

            HStack {
                Label(r.leftSec > 0 ? "\(ShomerFormat.stopwatch(r.leftSec)) left" : "Time is up", systemImage: "hourglass")
                    .foregroundStyle(r.isLow ? ShomerColors.warn : .secondary)
                Spacer()
                Label("This sitting " + (r.sittingSec < 60 ? "<1m" : ShomerFormat.hm(r.sittingSec / 60)), systemImage: "chair.lounge")
                    .foregroundStyle(.secondary)
            }
            .font(.caption)
            .monospacedDigit()
        }
    }

    @ViewBuilder
    private var idle: some View {
        HStack(spacing: 12) {
            Image(systemName: snap.agent.connected ? "stopwatch" : "exclamationmark.triangle")
                .font(.title3)
                .foregroundStyle(snap.agent.connected ? Color.secondary : ShomerColors.warn)
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                if !snap.agent.connected {
                    Text("Not counting").font(.subheadline.weight(.semibold))
                    Text("The browser helper on \(snap.config.deviceName) is not running, so time is not being measured.")
                        .font(.caption).foregroundStyle(.secondary)
                } else if let host = snap.live?.host {
                    Text("Nothing limited in front").font(.subheadline.weight(.semibold))
                    Text("\(ShomerFormat.siteName(host)) has no limit. The timer starts on a limited site or app.")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("Nothing limited in front").font(.subheadline.weight(.semibold))
                    Text("The timer starts when you open a limited site or app.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
    }
}

/// Today's entertainment: real time on every limited site and app, against your goal or what the limits allow,
/// and against your own 7-day average.
public struct EntertainmentTodayCard: View {
    let snap: ShomerSnapshot
    let tracker: LiveTimerTracker
    let goal: Int?
    var compact: Bool

    public init(snap: ShomerSnapshot, tracker: LiveTimerTracker, goal: Int?, compact: Bool = false) {
        self.snap = snap
        self.tracker = tracker
        self.goal = goal
        self.compact = compact
    }

    public var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            content(now: ctx.date)
        }
    }

    private func content(now: Date) -> some View {
        let usedMin = (tracker.entertainment(at: now)) / 60
        let allowed = snap.state.limits.filter(\.applies).reduce(0.0) { $0 + $1.allowedSec / 60 }
        let target = Double(goal ?? 0) > 0 ? Double(goal!) : allowed
        let pct = target > 0 ? usedMin / target : 0
        let avg = Self.priorAverage(snap)
        let dayStart = snap.state.nextReset - 86_400_000
        let blocked = snap.events.filter { $0.kind == "blocked" && $0.t >= dayStart }.count
        let reached = snap.state.limits.filter { $0.applies && $0.status == "off" }.count
        let ringColor = pct >= 1 ? ShomerColors.warn : ShomerColors.accent
        let ringSize: CGFloat = compact ? 78 : 96

        return HStack(spacing: compact ? 14 : 18) {
            ZStack {
                ShomerRing(progress: min(1, pct), lineWidth: compact ? 10 : 12, color: ringColor)
                    .frame(width: ringSize, height: ringSize)
                VStack(spacing: 0) {
                    Text("\(Int((pct * 100).rounded()))%")
                        .font(compact ? .headline.bold() : .title3.bold())
                        .monospacedDigit()
                    Text(goal != nil ? "of goal" : "of allowed")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("Entertainment today")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(ShomerFormat.hm(usedMin))
                        .font(compact ? .title2.bold() : .title.bold())
                        .monospacedDigit()
                    if target > 0 {
                        Text(goal != nil ? "of \(ShomerFormat.hm(target)) goal" : "of \(ShomerFormat.hm(target)) allowed")
                            .foregroundStyle(.secondary)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                if let avg, avg >= 1 {
                    let d = usedMin - avg
                    Text(abs(d) < 1 ? "Right at your 7-day average" : "\(ShomerFormat.hm(abs(d))) \(d < 0 ? "under" : "over") your 7-day average")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(d <= 0 ? ShomerColors.ok : ShomerColors.warn)
                }
                Text(footer(blocked: blocked, reached: reached))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }

    private func footer(blocked: Int, reached: Int) -> String {
        var parts = ["Resets at \(ShomerFormat.timeOf(snap.state.nextReset))"]
        if reached > 0 { parts.append("\(reached) \(reached == 1 ? "limit" : "limits") reached") }
        if blocked > 0 { parts.append("\(blocked) blocked \(blocked == 1 ? "visit" : "visits")") }
        return parts.joined(separator: " · ")
    }

    /// The average of the seven days before today, in minutes. A day still in progress would pull it down.
    public static func priorAverage(_ snap: ShomerSnapshot, days: Int = 7) -> Double? {
        guard let hist = snap.entertainment?.history, hist.count >= 2 else { return nil }
        let prior = hist.dropLast().suffix(days)
        guard !prior.isEmpty else { return nil }
        return Double(prior.reduce(0, +)) / Double(prior.count)
    }
}
