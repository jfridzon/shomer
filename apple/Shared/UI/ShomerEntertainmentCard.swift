import SwiftUI

/// The top of Insights: real minutes on every limited site and app (TikTok, Instagram, YouTube, Stremio...), without
/// pacing surcharges. Today against the average of the days before it in the chosen period, the clean streak, and
/// the personal goal when there is one. The charts below show the same days in detail.
public struct InsightsSummaryCard: View {
    let snap: ShomerSnapshot
    let period: Int
    let goal: Int?
    let streak: Int
    var compact: Bool

    public init(snap: ShomerSnapshot, period: Int, goal: Int?, streak: Int, compact: Bool = false) {
        self.snap = snap
        self.period = period
        self.goal = goal
        self.streak = streak
        self.compact = compact
    }

    public var body: some View {
        let hist = snap.entertainment?.history ?? []
        let today = Double(hist.last ?? 0)
        let avg = Self.average(hist, period: period)
        let delta = today - avg
        let figures = [
            Figure(title: "Today", value: ShomerFormat.hm(today), color: nil),
            Figure(title: "\(period)-day average", value: ShomerFormat.hm(avg), color: nil),
            Figure(title: delta <= 0 ? "Under average" : "Over average",
                   value: (delta <= 0 ? "−" : "+") + ShomerFormat.hm(abs(delta)),
                   color: delta <= 0 ? ShomerColors.ok : ShomerColors.warn),
            Figure(title: "Clean streak", value: "\(streak) \(streak == 1 ? "day" : "days")", color: streak > 0 ? ShomerColors.accent : nil),
        ]

        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Entertainment").font(.headline)
                Text("Every limited site and app, in real minutes").font(.caption).foregroundStyle(.secondary)
            }

            if compact {
                Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 12) {
                    GridRow { figureView(figures[0]); figureView(figures[1]) }
                    GridRow { figureView(figures[2]); figureView(figures[3]) }
                }
            } else {
                HStack(alignment: .top, spacing: 28) {
                    ForEach(figures) { figureView($0) }
                    Spacer(minLength: 0)
                }
            }

            if let goal, goal > 0 {
                VStack(alignment: .leading, spacing: 6) {
                    ProgressView(value: min(1, today / Double(goal)))
                        .tint(today > Double(goal) ? ShomerColors.warn : ShomerColors.ok)
                    Text(today > Double(goal)
                         ? "\(ShomerFormat.hm(today - Double(goal))) past your \(ShomerFormat.hm(Double(goal))) goal today"
                         : "\(ShomerFormat.hm(Double(goal) - today)) left of your \(ShomerFormat.hm(Double(goal))) goal today")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private struct Figure: Identifiable {
        let title: String
        let value: String
        let color: Color?
        var id: String { title }
    }

    private func figureView(_ f: Figure) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(f.title).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            Text(f.value)
                .font(compact ? .title3.weight(.semibold) : .title2.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(f.color ?? .primary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: compact ? .infinity : nil, alignment: .leading)
    }

    /// The average of the days before today inside the period. Today is still going, so it would pull it down.
    public static func average(_ hist: [Int], period: Int) -> Double {
        let prior = hist.dropLast().suffix(max(1, period))
        return prior.isEmpty ? 0 : Double(prior.reduce(0, +)) / Double(prior.count)
    }
}
