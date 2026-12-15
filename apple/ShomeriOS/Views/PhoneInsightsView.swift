import Charts
import SwiftUI

struct PhoneInsightsView: View {
    @Environment(PhoneStore.self) private var store
    let snap: ShomerSnapshot
    @State private var mode = "days"
    @State private var period = 7
    @State private var selectedDate: Date?
    @State private var selectedHour: Int?

    var body: some View {
        let rows = buildRows()
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    InsightsSummaryCard(snap: snap, period: period, goal: store.prefs.goal, streak: cleanStreak(), compact: true)
                        .padding(16)
                        .shomerGlass(cornerRadius: 22)

                    Picker("View", selection: $mode) {
                        Text("Days").tag("days")
                        Text("Hours").tag("hours")
                        Text("Pacing").tag("pace")
                    }
                    .pickerStyle(.segmented)

                    switch mode {
                    case "hours": hourlyCard
                    case "pace": pacingCard
                    default: daysCard(rows)
                    }

                    whereTimeGoes(rows)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .shomerPage("Insights")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Period", selection: $period) {
                            Text("Last 7 days").tag(7)
                            Text("Last 14 days").tag(14)
                            Text("Last 28 days").tag(28)
                        }
                    } label: {
                        Text("\(period)d").font(.subheadline.weight(.semibold))
                    }
                    .accessibilityLabel("Period: last \(period) days")
                }
            }
            .refreshable { await store.refresh() }
        }
    }

    // MARK: - Days

    private struct Row: Identifiable {
        let id: String
        let name: String
        let site: String
        let color: Color
        let values: [Int]   // the last `period` days, oldest first
        var total: Int { values.reduce(0, +) }
    }

    private struct Bar: Identifiable {
        let id: String
        let date: Date
        let name: String
        let minutes: Int
    }

    private func daysCard(_ rows: [Row]) -> some View {
        let dates = lastDates()
        let totals = dates.indices.map { i in rows.reduce(0) { $0 + $1.values[i] } }
        let bars = rows.flatMap { r in dates.indices.compactMap { i in r.values[i] > 0 ? Bar(id: "\(r.id)-\(i)", date: dates[i], name: r.name, minutes: r.values[i]) : nil } }
        let avg = totals.count > 1 ? Double(totals.dropLast().reduce(0, +)) / Double(totals.count - 1) : 0
        let goal = store.prefs.goal
        let selIdx = selectedDate.flatMap { d in dates.firstIndex { Calendar.current.isDate($0, inSameDayAs: d) } } ?? dates.count - 1
        let active = rows.filter { $0.total > 0 }

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Each day").font(.headline)
                Spacer()
                Text("Tap a day").font(.caption).foregroundStyle(.secondary)
            }

            Chart {
                ForEach(bars) { b in
                    BarMark(x: .value("Day", b.date, unit: .day), y: .value("Minutes", b.minutes))
                        .foregroundStyle(by: .value("Site", b.name))
                        .opacity(Calendar.current.isDate(b.date, inSameDayAs: dates[selIdx]) ? 1 : 0.55)
                }
                if avg >= 1 {
                    RuleMark(y: .value("Average", avg))
                        .foregroundStyle(Color.secondary)
                        .lineStyle(StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
                        .annotation(position: .top, alignment: .leading, spacing: 2) {
                            Text("avg \(ShomerFormat.hm(avg))").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                        }
                }
                if let goal {
                    RuleMark(y: .value("Goal", goal))
                        .foregroundStyle(ShomerColors.ok)
                        .lineStyle(StrokeStyle(lineWidth: 1.4))
                        .annotation(position: .top, alignment: .trailing, spacing: 2) {
                            Text("goal \(ShomerFormat.hm(Double(goal)))").font(.caption2.weight(.semibold)).foregroundStyle(ShomerColors.ok)
                        }
                }
            }
            .chartForegroundStyleScale(domain: scale(rows).names, range: scale(rows).colors)
            .chartLegend(.hidden)
            .chartXSelection(value: $selectedDate)
            .chartXAxis {
                AxisMarks(values: .stride(by: .day, count: period <= 7 ? 1 : 7)) { _ in
                    AxisValueLabel(format: period <= 7 ? .dateTime.weekday(.abbreviated) : .dateTime.month(.abbreviated).day())
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { v in
                    AxisGridLine()
                    AxisValueLabel { if let m = v.as(Int.self) { Text(ShomerFormat.hm(Double(m))) } }
                }
            }
            .frame(height: 200)
            .sensoryFeedback(.selection, trigger: selIdx)

            if !active.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(active) { r in
                            HStack(spacing: 5) {
                                Circle().fill(r.color).frame(width: 7, height: 7)
                                Text(r.name).font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }

            Divider()

            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Text(dates[selIdx].formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(ShomerFormat.hm(Double(totals[selIdx]))).font(.subheadline.bold()).monospacedDigit()
                }
                let items = rows.filter { $0.values[selIdx] > 0 }.sorted { $0.values[selIdx] > $1.values[selIdx] }
                if items.isEmpty {
                    Text("Nothing on limited sites that day.").font(.caption).foregroundStyle(.secondary)
                } else {
                    ForEach(items) { r in
                        HStack(spacing: 8) {
                            SiteIconView(domain: r.site, url: store.iconURL(for: r.site), size: 18)
                            Text(r.name).font(.caption)
                            Spacer()
                            Text(ShomerFormat.hm(Double(r.values[selIdx]))).font(.caption).monospacedDigit()
                        }
                    }
                }
            }
        }
        .padding(16)
        .shomerGlass(cornerRadius: 22)
    }

    // MARK: - Hours

    private var hourlyCard: some View {
        let hourly = hourlyTotals()
        let peak = hourly.enumerated().max(by: { $0.element < $1.element })?.offset ?? 0
        let active = selectedHour ?? peak

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Time of day").font(.headline)
                Spacer()
                if hourly.contains(where: { $0 > 0 }) {
                    Text("Busiest around \(hourLabel(peak))").font(.caption.weight(.semibold)).foregroundStyle(ShomerColors.accent)
                }
            }
            if hourly.allSatisfy({ $0 == 0 }) {
                Text("Not enough data yet. Check back in a few days.").font(.caption).foregroundStyle(.secondary)
            } else {
                Chart {
                    ForEach(0..<24, id: \.self) { h in
                        BarMark(x: .value("Hour", h), y: .value("Minutes", hourly[h]))
                            .foregroundStyle(h == active ? ShomerColors.accent : ShomerColors.accent.opacity(0.35))
                            .cornerRadius(2)
                    }
                }
                .chartXScale(domain: 0...23)
                .chartXAxis {
                    AxisMarks(values: [0, 6, 12, 18]) { v in
                        AxisValueLabel { if let h = v.as(Int.self) { Text(hourLabel(h)) } }
                    }
                }
                .chartYAxis(.hidden)
                .chartXSelection(value: Binding(get: { selectedHour }, set: { selectedHour = $0.map { max(0, min(23, $0)) } }))
                .frame(height: 140)

                Divider()
                HStack {
                    Text("\(hourLabel(active)) to \(hourLabel((active + 1) % 24))").font(.subheadline.weight(.semibold))
                    Spacer()
                    Text("\(ShomerFormat.hm(Double(hourly[active]))) over the last 4 weeks")
                        .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                }
            }
        }
        .padding(16)
        .shomerGlass(cornerRadius: 22)
    }

    // MARK: - Pacing

    @ViewBuilder
    private var pacingCard: some View {
        let paced = snap.state.limits.filter { $0.pacing?.enabled == true }
        VStack(alignment: .leading, spacing: 10) {
            Text("Pacing").font(.headline)
            Text("With pacing on, a long sitting uses up time faster. Short visits cost normal time. A break resets it.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .shomerGlass(cornerRadius: 22)

        if paced.isEmpty {
            Text("No limit has pacing on. Turn it on in Limits.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .padding(20)
                .shomerGlass(cornerRadius: 22)
        }
        ForEach(paced) { lim in
            let p = lim.pacing ?? PacingRuntime()
            let span = Double(max(1, p.graceMinutes + p.rampMinutes))
            let sessMin = Double(p.sessionSec) / 60
            let realLeft = p.multiplier > 0 ? (lim.leftSec / 60) / p.multiplier : lim.leftSec / 60
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    SiteIconView(domain: lim.sites.first ?? "", url: store.iconURL(for: lim.sites.first ?? ""), size: 24)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(lim.name).font(.headline)
                        Text("Normal for \(p.graceMinutes)m, then up to \(String(format: "%.1f", p.maxMultiplier))×").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(String(format: "%.1f×", p.multiplier))
                        .font(.subheadline.weight(.semibold)).monospacedDigit()
                        .foregroundStyle(ShomerColors.pacingColor(p.zone))
                }
                GeometryReader { g in
                    let w = g.size.width
                    let green = min(1, Double(p.graceMinutes) / span)
                    ZStack(alignment: .leading) {
                        HStack(spacing: 2) {
                            Capsule().fill(ShomerColors.ok.opacity(0.55)).frame(width: max(8, w * green))
                            Capsule().fill(ShomerColors.warn.opacity(0.5))
                        }
                        .frame(height: 8)
                        Circle().fill(.white).frame(width: 14, height: 14).shadow(radius: 2)
                            .offset(x: max(0, min(w - 14, w * min(1, sessMin / span) - 7)))
                    }
                }
                .frame(height: 14)
                HStack {
                    Text("This sitting \(ShomerFormat.hm(sessMin))")
                    Spacer()
                    Text("About \(ShomerFormat.hm(realLeft)) of real time left")
                }
                .font(.caption).foregroundStyle(.secondary).monospacedDigit()
            }
            .padding(16)
            .shomerGlass(cornerRadius: 22)
        }
    }

    // MARK: - Where the time goes

    private func whereTimeGoes(_ rows: [Row]) -> some View {
        let sorted = rows.filter { $0.total > 0 }.sorted { $0.total > $1.total }
        let mx = max(1, sorted.first?.total ?? 1)
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Where the time goes").font(.headline)
                Spacer()
                Text("per day, last \(period) days").font(.caption).foregroundStyle(.secondary)
            }
            if sorted.isEmpty {
                Text("Nothing yet.").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(sorted) { r in
                HStack(spacing: 10) {
                    SiteIconView(domain: r.site, url: store.iconURL(for: r.site), size: 24)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(r.name).font(.subheadline.weight(.medium))
                            Spacer()
                            Text(ShomerFormat.hm(Double(r.total) / Double(period))).font(.caption).foregroundStyle(.secondary).monospacedDigit()
                        }
                        ProgressView(value: Double(r.total) / Double(mx)).tint(r.color)
                    }
                }
            }
        }
        .padding(16)
        .shomerGlass(cornerRadius: 22)
    }

    // MARK: - Data

    /// One row per limited site (sites from Shomer's database), plus one per app limit such as Stremio.
    private func buildRows() -> [Row] {
        var out: [Row] = []
        var seen = Set<String>()
        for l in snap.config.limits {
            if l.isApp || snap.siteHistory == nil {
                let vals = padded(snap.history[l.id] ?? [])
                out.append(Row(id: l.id, name: l.name, site: l.sites.first ?? "", color: ShomerColors.brandColor(for: l.sites.first ?? l.id), values: vals))
                continue
            }
            for s in l.sites where seen.insert(s).inserted {
                let vals = padded(snap.siteHistory?[s] ?? [])
                out.append(Row(id: s, name: ShomerFormat.siteName(s), site: s, color: ShomerColors.brandColor(for: s), values: vals))
            }
        }
        return out
    }

    /// One color per series name (two domains can share a name, like youtube.com and m.youtube.com).
    private func scale(_ rows: [Row]) -> (names: [String], colors: [Color]) {
        var names: [String] = [], colors: [Color] = []
        for r in rows where !names.contains(r.name) {
            names.append(r.name)
            colors.append(r.color)
        }
        return (names, colors)
    }

    private func padded(_ arr: [Int]) -> [Int] {
        let vals = Array(arr.suffix(period))
        return Array(repeating: 0, count: max(0, period - vals.count)) + vals
    }

    private func lastDates() -> [Date] {
        let today = Date(timeIntervalSince1970: snap.now / 1000)
        return (0..<period).map { Calendar.current.date(byAdding: .day, value: $0 - (period - 1), to: today) ?? today }
    }

    private func hourlyTotals() -> [Int] {
        var totals = Array(repeating: 0, count: 24)
        for row in snap.heat ?? [] {
            for h in 0..<min(24, row.count) { totals[h] += row[h] }
        }
        return totals
    }

    private func hourLabel(_ h: Int) -> String {
        h == 0 ? "12 AM" : h < 12 ? "\(h) AM" : h == 12 ? "12 PM" : "\(h - 12) PM"
    }

    private func cleanStreak() -> Int {
        var streak = 0
        let count = snap.days.count
        guard count > 0 else { return 0 }
        for i in stride(from: count - 1, through: max(0, count - 28), by: -1) {
            let ok = snap.config.limits.allSatisfy { l in
                let arr = snap.history[l.id] ?? []
                return (i < arr.count ? arr[i] : 0) <= l.minutes
            }
            if ok { streak += 1 } else { break }
        }
        return streak
    }
}
