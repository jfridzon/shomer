import Charts
import SwiftUI

/// Insights: all the time on limited things (TikTok, Instagram, YouTube, Stremio...) per day, without pacing
/// surcharges. Today against the 7-day average, and four weeks of bars with the 7-day moving average over them.
public struct EntertainmentCard: View {
    let snap: ShomerSnapshot
    var compact = false

    public init(snap: ShomerSnapshot, compact: Bool = false) {
        self.snap = snap
        self.compact = compact
    }

    private struct Day: Identifiable {
        let id: Int
        let date: Date
        let minutes: Int
        let average: Double?
        let isToday: Bool
    }

    public var body: some View {
        if let hist = snap.entertainment?.history, hist.count >= 2 {
            let days = build(hist)
            let today = Double(hist.last ?? 0)
            // the week before today: a day still in progress would pull the average down
            let prior = hist.dropLast().suffix(7)
            let avg = prior.isEmpty ? 0 : Double(prior.reduce(0, +)) / Double(prior.count)
            let delta = today - avg

            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Entertainment").font(.headline)
                        Text("Every limited site and app, real minutes").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                }

                HStack(spacing: compact ? 16 : 28) {
                    figure("Today", ShomerFormat.hm(today), nil)
                    figure("7-day average", ShomerFormat.hm(avg), nil)
                    figure(delta <= 0 ? "Under average" : "Over average",
                           (delta <= 0 ? "−" : "+") + ShomerFormat.hm(abs(delta)),
                           delta <= 0 ? ShomerColors.ok : ShomerColors.warn)
                    Spacer(minLength: 0)
                }

                Chart(days) { d in
                    BarMark(x: .value("Day", d.date, unit: .day), y: .value("Minutes", d.minutes))
                        .foregroundStyle(d.isToday ? ShomerColors.accent : ShomerColors.accent.opacity(0.35))
                        .cornerRadius(3)
                    if let a = d.average {
                        LineMark(x: .value("Day", d.date, unit: .day), y: .value("7-day average", a))
                            .foregroundStyle(ShomerColors.warn)
                            .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
                            .interpolationMethod(.monotone)
                    }
                }
                .chartYAxis {
                    AxisMarks(position: .leading) { v in
                        AxisGridLine()
                        AxisValueLabel { if let m = v.as(Int.self) { Text(ShomerFormat.hm(Double(m))) } }
                    }
                }
                .chartXAxis {
                    AxisMarks(values: .stride(by: .day, count: 7)) { _ in
                        AxisGridLine()
                        AxisValueLabel(format: .dateTime.month(.abbreviated).day())
                    }
                }
                .frame(height: compact ? 130 : 160)

                HStack(spacing: 14) {
                    legend(ShomerColors.accent, "Minutes that day")
                    legend(ShomerColors.warn, "7-day average")
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
            .padding(compact ? 14 : 18)
        }
    }

    private func build(_ hist: [Int]) -> [Day] {
        let cal = Calendar.current
        let dates: [Date] = snap.days.count == hist.count
            ? snap.days.map { Self.parse($0) ?? Date() }
            : hist.indices.map { cal.date(byAdding: .day, value: $0 - (hist.count - 1), to: Date()) ?? Date() }
        return hist.indices.map { i in
            let window = hist[max(0, i - 6)...i]
            return Day(id: i, date: dates[i], minutes: hist[i], average: i >= 6 ? Double(window.reduce(0, +)) / Double(window.count) : nil, isToday: i == hist.count - 1)
        }
    }

    private static func parse(_ key: String) -> Date? {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = .current
        return f.date(from: key)
    }

    private func figure(_ title: String, _ value: String, _ color: Color?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(compact ? .headline : .title3.weight(.semibold)).monospacedDigit().foregroundStyle(color ?? .primary)
        }
    }

    private func legend(_ c: Color, _ t: String) -> some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 2).fill(c).frame(width: 10, height: 4)
            Text(t)
        }
    }
}
