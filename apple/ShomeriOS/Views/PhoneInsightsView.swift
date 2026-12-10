import SwiftUI

struct PhoneInsightsView: View {
    @Environment(PhoneStore.self) private var store
    let snap: ShomerSnapshot
    @State private var selectedDay = 6
    @State private var selectedHour: Int?
    @State private var mode = "daily"

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    PhonePageHeader(title: "Insights", isOpen: snap.state.focus == nil)

                    Picker("", selection: $mode) {
                        Text("Daily").tag("daily")
                        Text("Anti-Binge").tag("pacing")
                        Text("Hourly").tag("hourly")
                        Text("Sites").tag("sites")
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)

                    let sr = buildSeries()
                    let totals = (0..<7).map { i in sr.reduce(0) { $0 + $1.values[i] } }
                    let avg = Double(totals.reduce(0, +)) / 7.0
                    let within = (0..<7).filter { i in
                        snap.config.limits.allSatisfy { ((snap.history[$0.id] ?? []).suffix(7).dropFirst(i).first ?? 0) <= $0.minutes }
                    }.count
                    let streak = currentCleanStreak()

                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                        statCard(title: "Daily average", value: ShomerFormat.hm(avg))
                        statCard(title: "Within limits", value: "\(within) of 7 days")
                        statCard(title: "Clean streak", value: "\(streak) \(streak == 1 ? "day" : "days")")
                        statCard(title: "Blocked visits", value: "\(snap.events.filter { $0.kind == "blocked" }.count)")
                    }

                    if mode == "daily" {
                        dailyCard(sr: sr, totals: totals)
                    } else if mode == "pacing" {
                        antiBingePhoneCard
                    } else if mode == "hourly" {
                        hourlyPhoneCard
                    }

                    whereTimeGoesCard(sr: sr)
                }
                .shomerGlassContainer(spacing: 12)
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 16)
            }
            .shomerPhonePage()
            .refreshable { await store.refresh() }
        }
    }

    private func dailyCard(sr: [SiteRow], totals: [Int]) -> some View {
        let activeLegend = sr.filter { $0.total > 0 }
        let mx = max(60, totals.max() ?? 60)

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Last 7 days").font(.headline)
                Spacer()
                Text("Tap a day").font(.caption).foregroundStyle(.secondary)
            }

            if !activeLegend.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        ForEach(activeLegend) { item in
                            HStack(spacing: 5) {
                                Circle().fill(item.color).frame(width: 7, height: 7)
                                Text(item.name).font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }

            HStack(alignment: .bottom, spacing: 8) {
                ForEach(0..<7, id: \.self) { i in
                    Button {
                        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                        selectedDay = i
                    } label: {
                        VStack(spacing: 4) {
                            VStack(spacing: 1.5) {
                                ForEach(sr.indices, id: \.self) { j in
                                    let v = sr[j].values[i]
                                    if v > 0 {
                                        RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                                            .fill(sr[j].color.opacity(0.95))
                                            .frame(height: max(3, CGFloat(v) / CGFloat(mx) * 110))
                                    }
                                }
                            }
                            .frame(height: 112, alignment: .bottom)
                            Text(dayShort(6 - i))
                                .font(.caption2.weight(selectedDay == i ? .bold : .regular))
                                .foregroundStyle(selectedDay == i ? ShomerColors.accent : .secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                        .background(selectedDay == i ? ShomerColors.accent.opacity(0.10) : Color.clear, in: RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                }
            }
            .animation(nil, value: snap.now)

            Divider()
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(dayLong(6 - selectedDay)).font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(ShomerFormat.hm(Double(totals[selectedDay]))).font(.subheadline.bold()).monospacedDigit()
                }
                let active = sr.filter { $0.values[selectedDay] > 0 }
                if active.isEmpty {
                    Text("Nothing that day.").font(.caption).foregroundStyle(.secondary)
                } else {
                    ForEach(active) { item in
                        HStack(spacing: 8) {
                            Circle().fill(item.color).frame(width: 8, height: 8)
                            SiteIconView(domain: item.site, url: store.iconURL(for: item.site), size: 16)
                            Text(item.name).font(.caption)
                            Spacer()
                            Text(ShomerFormat.hm(Double(item.values[selectedDay]))).font(.caption).monospacedDigit()
                        }
                    }
                }
            }
        }
        .padding(16)
        .shomerGlass(cornerRadius: 18)
    }

    @ViewBuilder
    private var antiBingePhoneCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(snap.state.limits) { lim in
                let p = lim.pacing ?? PacingRuntime()
                let totalSpan = Double(max(1, p.graceMinutes + p.rampMinutes))
                let sessMin = Double(p.sessionSec) / 60.0
                let realLeftMin = p.multiplier > 0 ? (lim.leftSec / 60.0) / p.multiplier : lim.leftSec / 60.0

                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        SiteIconView(domain: lim.sites.first ?? "", url: store.iconURL(for: lim.sites.first ?? ""), size: 22)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(lim.name).font(.headline)
                            Text(p.enabled ? "Grace \(p.graceMinutes)m · Max \(String(format: "%.1f×", p.maxMultiplier))" : "Anti-binge off (steady 1.0×)")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if p.enabled { PacingPill(pacing: p) }
                    }

                    if p.enabled {
                        GeometryReader { g in
                            let w = g.size.width
                            let greenFrac = min(1.0, Double(p.graceMinutes) / totalSpan)
                            let pos = min(1.0, max(0.0, sessMin / totalSpan))
                            ZStack(alignment: .leading) {
                                HStack(spacing: 2) {
                                    RoundedRectangle(cornerRadius: 3)
                                        .fill(Color(red: 0.44, green: 0.72, blue: 0.58).opacity(0.7))
                                        .frame(width: max(8, w * greenFrac))
                                    RoundedRectangle(cornerRadius: 3)
                                        .fill(Color(red: 0.85, green: 0.62, blue: 0.42).opacity(0.7))
                                        .frame(width: max(8, w * max(0, (1 - greenFrac) * 0.6)))
                                    RoundedRectangle(cornerRadius: 3)
                                        .fill(Color(red: 0.80, green: 0.45, blue: 0.47).opacity(0.7))
                                        .frame(maxWidth: .infinity)
                                }
                                .frame(height: 8)
                                Circle()
                                    .fill(.white)
                                    .frame(width: 12, height: 12)
                                    .shadow(radius: 2)
                                    .offset(x: max(0, min(w - 12, w * pos - 6)))
                            }
                        }
                        .frame(height: 12)

                        HStack {
                            Text("Session \(ShomerFormat.hm(sessMin))")
                            Spacer()
                            Text("~\(ShomerFormat.hm(realLeftMin)) left at \(String(format: "%.1f×", p.multiplier))")
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                    }

                    if let subs = lim.sublimits, !subs.isEmpty {
                        Divider()
                        ForEach(subs) { sub in
                            HStack(spacing: 8) {
                                Text(ShomerFormat.siteName(sub.domain)).font(.caption.weight(.medium))
                                ProgressView(value: sub.allowedSec > 0 ? min(1, sub.usedSec / sub.allowedSec) : 0)
                                    .tint(sub.status == "off" ? ShomerColors.warn : ShomerColors.brandColor(for: sub.domain))
                                Text("\(ShomerFormat.hm(min(sub.usedSec, sub.allowedSec) / 60))/\(ShomerFormat.hm(Double(sub.minutes)))")
                                    .font(.caption2).foregroundStyle(.secondary).monospacedDigit()
                            }
                        }
                    }
                }
                .padding(16)
                .shomerGlass(cornerRadius: 18)
            }
        }
    }

    private var hourlyPhoneCard: some View {
        let hourly = hourlyAverages()
        let maxH = max(1, hourly.max() ?? 1)
        let peakHr = hourly.enumerated().max(by: { $0.element < $1.element })?.offset ?? 0
        let activeH = selectedHour ?? peakHr

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Usage by hour").font(.headline)
                Spacer()
                Text("Peak: \(hourLabel(peakHr))")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ShomerColors.accent)
            }
            if hourly.allSatisfy({ $0 == 0 }) {
                Text("Not enough hourly data yet.").font(.caption).foregroundStyle(.secondary)
            } else {
                HStack(alignment: .bottom, spacing: 2) {
                    ForEach(0..<24, id: \.self) { h in
                        let v = hourly[h]
                        let isSel = h == activeH
                        Button {
                            selectedHour = h
                        } label: {
                            VStack(spacing: 4) {
                                RoundedRectangle(cornerRadius: 2.5)
                                    .fill(isSel ? ShomerColors.accent : (h == peakHr ? Color(red: 0.82, green: 0.58, blue: 0.48) : ShomerColors.accent.opacity(v > 0 ? 0.55 : 0.14)))
                                    .frame(height: max(3, CGFloat(v) / CGFloat(maxH) * 100))
                                Text(h % 6 == 0 ? "\(h)" : " ")
                                    .font(.system(size: 8))
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(height: 118, alignment: .bottom)
                .animation(nil, value: snap.now)

                Divider()
                HStack {
                    Text(hourLabel(activeH)).font(.subheadline.weight(.semibold))
                    Spacer()
                    Text("\(ShomerFormat.hm(Double(hourly[activeH]))) across 28 days")
                        .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                }
            }
        }
        .padding(16)
        .shomerGlass(cornerRadius: 18)
    }

    private func whereTimeGoesCard(sr: [SiteRow]) -> some View {
        let sorted = sr.sorted { $0.total > $1.total }
        let mx = max(1, sorted.first?.total ?? 1)
        return VStack(alignment: .leading, spacing: 10) {
            Text("Where the time goes").font(.headline)
            ForEach(sorted) { item in
                HStack(spacing: 10) {
                    SiteIconView(domain: item.site, url: store.iconURL(for: item.site), size: 22)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(item.name).font(.subheadline.weight(.medium))
                            Spacer()
                            Text("\(ShomerFormat.hm(Double(item.total) / 7.0)) / day")
                                .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                        }
                        ProgressView(value: Double(item.total) / Double(mx)).tint(item.color)
                    }
                }
            }
        }
        .padding(16)
        .shomerGlass(cornerRadius: 18)
    }

    private func statCard(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title3.bold()).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .shomerGlass(cornerRadius: 16)
    }

    private func currentCleanStreak() -> Int {
        var streak = 0
        let count = snap.days.count
        for i in stride(from: count - 1, through: max(0, count - 28), by: -1) {
            let ok = snap.config.limits.allSatisfy { l in
                let arr = snap.history[l.id] ?? []
                return (i < arr.count ? arr[i] : 0) <= l.minutes
            }
            if ok { streak += 1 } else { break }
        }
        return streak
    }

    private func hourlyAverages() -> [Int] {
        var totals = Array(repeating: 0, count: 24)
        guard let heat = snap.heat else { return totals }
        for row in heat {
            for h in 0..<min(24, row.count) { totals[h] += row[h] }
        }
        return totals
    }

    private func hourLabel(_ h: Int) -> String {
        if h == 0 { return "12 AM" }
        if h < 12 { return "\(h) AM" }
        if h == 12 { return "12 PM" }
        return "\(h - 12) PM"
    }

    private struct SiteRow: Identifiable {
        let id: String
        let name: String
        let site: String
        let color: Color
        let values: [Int]
        var total: Int { values.reduce(0, +) }
    }

    private func buildSeries() -> [SiteRow] {
        if let sh = snap.siteHistory {
            var unique: [String] = []
            var seen = Set<String>()
            for l in snap.config.limits {
                for s in l.sites where seen.insert(s).inserted {
                    unique.append(s)
                }
            }
            return unique.map { s in
                let vals = Array((sh[s] ?? []).suffix(7))
                let padded = Array(repeating: 0, count: max(0, 7 - vals.count)) + vals
                return SiteRow(id: s, name: ShomerFormat.siteName(s), site: s, color: ShomerColors.brandColor(for: s), values: padded)
            }
        }
        return snap.config.limits.map { l in
            let vals = Array((snap.history[l.id] ?? []).suffix(7))
            let padded = Array(repeating: 0, count: max(0, 7 - vals.count)) + vals
            return SiteRow(id: l.id, name: l.name, site: l.sites.first ?? "", color: ShomerColors.brandColor(for: l.sites.first ?? l.id), values: padded)
        }
    }

    private func dayShort(_ daysAgo: Int) -> String {
        let d = Date(timeIntervalSince1970: snap.now / 1000.0 - Double(daysAgo) * 86400)
        let df = DateFormatter()
        df.dateFormat = "EEEEE"
        return df.string(from: d)
    }

    private func dayLong(_ daysAgo: Int) -> String {
        let d = Date(timeIntervalSince1970: snap.now / 1000.0 - Double(daysAgo) * 86400)
        let df = DateFormatter()
        df.dateFormat = "EEEE, MMM d"
        return df.string(from: d)
    }
}
