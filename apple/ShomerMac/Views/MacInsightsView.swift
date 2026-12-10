import SwiftUI

public struct MacInsightsView: View {
    @Environment(MacStore.self) private var store
    public let snap: ShomerSnapshot
    public var availableWidth: CGFloat = 700

    @State private var period = 7
    @State private var mode = "daily"
    @State private var selectedOffset = 0
    @State private var selectedHour: Int?

    public init(snap: ShomerSnapshot, availableWidth: CGFloat = 700) {
        self.snap = snap
        self.availableWidth = availableWidth
    }

    public var body: some View {
        let w = availableWidth
        let series = buildSeries()
        let totals = (0..<period).map { i in series.reduce(0) { $0 + $1.values[i] } }

        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header(availableWidth: w)

                kpiGrid(series: series, totals: totals)

                if mode == "daily" {
                    dailyChartCard(series: series, totals: totals)
                    weekdayPatternCard(totals: totals)
                } else if mode == "pacing" {
                    antiBingeHub
                } else if mode == "hourly" {
                    hourlyCard
                    rhythmCard
                }

                whereTimeGoesCard(series: series, totals: totals)

                if mode == "sites" {
                    habitConsistencyCard
                }
            }
            .shomerGlassContainer(spacing: 14)
            .padding(.horizontal, w < 460 ? 14 : 22)
            .padding(.top, w < 460 ? 10 : 14)
            .padding(.bottom, 22)
        }
    }

    // MARK: - Responsive Header & Pure-SwiftUI Pill Controls (zero frame-0 jump)

    @ViewBuilder
    private func header(availableWidth: CGFloat) -> some View {
        let wide = availableWidth >= 660
        if wide {
            HStack(alignment: .bottom, spacing: 12) {
                headerTitle
                Spacer(minLength: 12)
                controls(stackVertically: false)
            }
        } else {
            VStack(alignment: .leading, spacing: 10) {
                headerTitle
                controls(stackVertically: availableWidth < 520)
            }
        }
    }

    private var headerTitle: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(mode == "pacing" ? "Live burn rate, breaks & sub-limits" : "Last \(period) days")
                .font(availableWidth < 460 ? .caption : .subheadline)
                .foregroundStyle(.secondary)
            Text("Insights")
                .font(availableWidth < 460 ? .title2.bold() : .largeTitle.bold())
        }
    }

    @ViewBuilder
    private func controls(stackVertically: Bool) -> some View {
        let modeTabs: [(String, String)] = [
            ("daily", "Daily"),
            ("pacing", "Anti-Binge"),
            ("hourly", "Hourly"),
            ("sites", "Sites"),
        ]
        let periodTabs: [(Int, String)] = [
            (7, "7d"),
            (14, "14d"),
            (28, "28d"),
        ]

        let modeControl = ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(modeTabs, id: \.0) { tag, title in
                    let active = mode == tag
                    Button {
                        mode = tag
                    } label: {
                        Text(title)
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                            .fixedSize()
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .foregroundStyle(active ? .white : .secondary)
                            .background(active ? ShomerColors.accent : Color.clear, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
        }
        .background(Color.primary.opacity(0.06), in: Capsule())
        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08)))
        .fixedSize(horizontal: availableWidth >= 410, vertical: true)

        let periodControl = HStack(spacing: 4) {
            ForEach(periodTabs, id: \.0) { val, title in
                let active = period == val
                Button {
                    period = val
                    selectedOffset = 0
                } label: {
                    Text(title)
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                        .fixedSize()
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .foregroundStyle(active ? .white : .secondary)
                        .background(active ? ShomerColors.accent : Color.clear, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Color.primary.opacity(0.06), in: Capsule())
        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08)))
        .fixedSize()

        if stackVertically {
            VStack(alignment: .leading, spacing: 8) {
                modeControl
                if mode == "daily" || mode == "sites" {
                    periodControl
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            HStack(spacing: 8) {
                modeControl
                if mode == "daily" || mode == "sites" {
                    periodControl
                }
            }
        }
    }

    // MARK: - KPI Cards

    private func kpiGrid(series: [SiteSeries], totals: [Int]) -> some View {
        let avg = Double(totals.reduce(0, +)) / Double(max(1, period))
        let half = max(1, period / 2)
        let prevAvg = Double(totals.prefix(half).reduce(0, +)) / Double(half)
        let recentAvg = Double(totals.suffix(half).reduce(0, +)) / Double(half)
        let delta = Int((recentAvg - prevAvg).rounded())
        let deltaText = delta == 0 ? "Steady vs prior" : (delta < 0 ? "↓ \(ShomerFormat.hm(Double(-delta)))/day" : "↑ \(ShomerFormat.hm(Double(delta)))/day")

        let withinDays = (0..<period).filter { dayWithinLimits(historyIdx: 28 - period + $0) }.count
        let pct = Int((Double(withinDays) / Double(max(1, period)) * 100).rounded())
        let streak = currentCleanStreak()
        let blockedCount = snap.events.filter { $0.kind == "blocked" }.count

        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 155), spacing: 12)], spacing: 12) {
            statCard(title: "Daily average", value: ShomerFormat.hm(avg), foot: deltaText, footColor: delta <= 0 ? ShomerColors.ok : ShomerColors.warn)
            statCard(title: "Within limits", value: "\(withinDays) of \(period)d", foot: "\(pct)% on target", footColor: pct >= 70 ? ShomerColors.ok : .secondary)
            statCard(title: "Clean streak", value: "\(streak) \(streak == 1 ? "day" : "days")", foot: "Consecutive under limit", footColor: streak > 0 ? ShomerColors.accent : .secondary)
            statCard(title: "Blocked visits", value: "\(blockedCount)", foot: "Recorded interceptions", footColor: .secondary)
        }
    }

    // MARK: - 1. Daily View (Interactive Pastel Stacked Bar + Legend + Weekday Pattern)

    private func dailyChartCard(series: [SiteSeries], totals: [Int]) -> some View {
        let dailyBudget = snap.config.limits.reduce(0) { $0 + $1.minutes }
        let maxVal = max(60, max(dailyBudget, totals.max() ?? 60))
        let idx = max(0, min(period - 1, period - 1 - selectedOffset))
        let selTitle = fullDayLabel(offsetFromEnd: period - 1 - idx)
        let activeLegend = series.filter { $0.total > 0 }

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Time per day").font(.headline)
                Spacer()
                Text("Click any day").font(.caption).foregroundStyle(.secondary)
            }

            if !activeLegend.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 12) {
                        ForEach(activeLegend) { s in
                            HStack(spacing: 5) {
                                Circle().fill(s.color).frame(width: 8, height: 8)
                                Text(s.name).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }

            ZStack(alignment: .bottom) {
                if dailyBudget > 0 {
                    let lineY = CGFloat(dailyBudget) / CGFloat(maxVal) * 140
                    VStack(spacing: 0) {
                        Spacer()
                        HStack(spacing: 6) {
                            Rectangle()
                                .fill(Color.primary.opacity(0.18))
                                .frame(height: 1)
                            Text("Goal \(ShomerFormat.hm(Double(dailyBudget)))")
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(.secondary)
                        }
                        .offset(y: -(lineY + 22))
                    }
                    .frame(height: 170)
                    .allowsHitTesting(false)
                }

                HStack(alignment: .bottom, spacing: period > 14 ? 3 : 6) {
                    ForEach(0..<period, id: \.self) { i in
                        let isSel = i == idx
                        Button {
                            withAnimation(.shomer) { selectedOffset = period - 1 - i }
                        } label: {
                            VStack(spacing: 4) {
                                VStack(spacing: 1.5) {
                                    ForEach(series.indices, id: \.self) { sIdx in
                                        let v = series[sIdx].values[i]
                                        if v > 0 {
                                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                                .fill(series[sIdx].color.opacity(0.95))
                                                .frame(height: max(3, CGFloat(v) / CGFloat(maxVal) * 140))
                                        }
                                    }
                                }
                                .frame(maxHeight: 140, alignment: .bottom)
                                Text(dayLabel(offsetFromEnd: period - 1 - i))
                                    .font(.caption2.weight(isSel ? .bold : .regular))
                                    .foregroundStyle(isSel ? ShomerColors.accent : .secondary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                            .background(isSel ? ShomerColors.accent.opacity(0.11) : Color.clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(height: 170, alignment: .bottom)
                .animation(nil, value: snap.now)
            }

            Divider()
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(selTitle).font(.subheadline.weight(.semibold))
                    Spacer()
                    let pctText = dailyBudget > 0 ? " · \(Int((Double(totals[idx]) / Double(dailyBudget) * 100).rounded()))% of goal" : ""
                    Text("\(ShomerFormat.hm(Double(totals[idx])))\(pctText)")
                        .font(.subheadline.bold())
                        .monospacedDigit()
                }
                let dayItems = series.filter { $0.values[idx] > 0 }.sorted { $0.values[idx] > $1.values[idx] }
                if dayItems.isEmpty {
                    Text("No limited site usage recorded that day.").font(.caption).foregroundStyle(.secondary)
                } else {
                    ForEach(dayItems) { item in
                        HStack(spacing: 8) {
                            Circle().fill(item.color).frame(width: 8, height: 8)
                            SiteIconView(domain: item.site, url: store.iconURL(for: item.site), size: 16)
                            Text(item.name).font(.caption)
                            Spacer()
                            Text(ShomerFormat.hm(Double(item.values[idx]))).font(.caption).monospacedDigit()
                        }
                    }
                }
            }
        }
        .padding(18)
        .shomerGlass(cornerRadius: 20)
    }

    private func weekdayPatternCard(totals: [Int]) -> some View {
        let cal = Calendar.current
        var sums = Array(repeating: 0, count: 7)
        var counts = Array(repeating: 0, count: 7)
        for i in 0..<period {
            let offsetFromEnd = period - 1 - i
            let d = Date(timeIntervalSince1970: snap.now / 1000.0 - Double(offsetFromEnd) * 86400)
            let wd = max(0, min(6, cal.component(.weekday, from: d) - 1))
            sums[wd] += totals[i]
            counts[wd] += 1
        }
        let avgs = (0..<7).map { counts[$0] > 0 ? Double(sums[$0]) / Double(counts[$0]) : 0.0 }
        let maxA = max(10.0, avgs.max() ?? 10.0)
        let peakWd = avgs.enumerated().max(by: { $0.element < $1.element })?.offset ?? 0
        let labels = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("By day of week").font(.headline)
                Spacer()
                Text("Heaviest: \(labels[peakWd]) · \(ShomerFormat.hm(avgs[peakWd]))")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ShomerColors.accent)
            }
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(0..<7, id: \.self) { wd in
                    VStack(spacing: 4) {
                        Text(avgs[wd] >= 1 ? ShomerFormat.hm(avgs[wd]) : "0m")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(wd == peakWd ? ShomerColors.accent.opacity(0.72) : ShomerColors.accent.opacity(0.32))
                            .frame(height: max(6, CGFloat(avgs[wd] / maxA) * 64))
                        Text(labels[wd])
                            .font(.caption2.weight(wd == peakWd ? .bold : .regular))
                            .foregroundStyle(wd == peakWd ? ShomerColors.accent : .secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 102, alignment: .bottom)
        }
        .padding(18)
        .shomerGlass(cornerRadius: 20)
    }

    // MARK: - 2. Anti-Binge (Pacing, Session Streaks, Curve, Sub-limits, Blocks)

    @ViewBuilder
    private var antiBingeHub: some View {
        let blockReasons = reasonCounts()
        let paceEvents = snap.events.filter { $0.kind == "cooldown" || $0.kind == "limit" || $0.kind == "blocked" }.prefix(8)

        VStack(alignment: .leading, spacing: 14) {
            ForEach(snap.state.limits) { lim in
                let p = lim.pacing ?? PacingRuntime()
                let totalSpan = Double(max(1, p.graceMinutes + p.rampMinutes))
                let sessMin = Double(p.sessionSec) / 60.0
                let pos = min(1.0, max(0.0, sessMin / totalSpan))
                let greenFrac = min(1.0, Double(p.graceMinutes) / totalSpan)
                let realLeftMin = p.multiplier > 0 ? (lim.leftSec / 60.0) / p.multiplier : lim.leftSec / 60.0

                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 10) {
                        SiteIconView(domain: lim.sites.first ?? "", url: store.iconURL(for: lim.sites.first ?? ""), size: 26)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(lim.name).font(.headline)
                            Text(p.enabled ? "Grace \(p.graceMinutes)m · Ramp \(p.rampMinutes)m · Max \(String(format: "%.1f×", p.maxMultiplier)) · Cooldown \(p.cooldownMinutes)m" : "Anti-binge pacing is off (steady 1.0× burn)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if p.enabled {
                            PacingPill(pacing: p)
                        }
                    }

                    // 3-zone visual gauge with live position pin
                    GeometryReader { g in
                        let w = g.size.width
                        ZStack(alignment: .leading) {
                            HStack(spacing: 2) {
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(Color(red: 0.44, green: 0.72, blue: 0.58).opacity(0.65))
                                    .frame(width: max(8, w * greenFrac))
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(Color(red: 0.85, green: 0.62, blue: 0.42).opacity(0.65))
                                    .frame(width: max(8, w * max(0, (1.0 - greenFrac) * 0.6)))
                                RoundedRectangle(cornerRadius: 4)
                                    .fill(Color(red: 0.80, green: 0.45, blue: 0.47).opacity(0.68))
                                    .frame(maxWidth: .infinity)
                            }
                            .frame(height: 10)

                            if p.enabled {
                                Circle()
                                    .fill(.white)
                                    .frame(width: 14, height: 14)
                                    .shadow(radius: 3)
                                    .offset(x: max(0, min(w - 14, w * pos - 7)))
                            }
                        }
                    }
                    .frame(height: 14)

                    // Burn projection + curve preview + quick 1-tap preset switcher
                    if p.enabled {
                        HStack(spacing: 14) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Current streak").font(.caption2).foregroundStyle(.secondary)
                                Text(ShomerFormat.hm(sessMin)).font(.subheadline.bold()).monospacedDigit()
                            }
                            Divider().frame(height: 24)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Real time remaining").font(.caption2).foregroundStyle(.secondary)
                                Text("~\(ShomerFormat.hm(realLeftMin)) at \(String(format: "%.1f×", p.multiplier))")
                                    .font(.subheadline.bold())
                                    .monospacedDigit()
                            }
                            if p.breakMinutes > 0 {
                                Divider().frame(height: 24)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Forced break").font(.caption2).foregroundStyle(.secondary)
                                    Text("\(p.breakMinutes)m after max").font(.subheadline.bold())
                                }
                            }
                            Spacer()
                        }

                        // Step curve preview across 0..totalSpan
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Escalation curve (minutes continuous use)").font(.caption2).foregroundStyle(.secondary)
                            HStack(alignment: .bottom, spacing: 4) {
                                ForEach(0..<10, id: \.self) { step in
                                    let minMark = Double(step) * max(3.0, ceil(totalSpan / 9.0))
                                    let mult = multiplierAt(minutes: minMark, pacing: p.asConfig)
                                    let frac = (mult - 1.0) / max(0.25, p.maxMultiplier - 1.0)
                                    VStack(spacing: 3) {
                                        RoundedRectangle(cornerRadius: 3)
                                            .fill(zoneColorFor(fraction: frac, inGrace: minMark <= Double(p.graceMinutes)))
                                            .frame(height: max(6, CGFloat(mult / max(1.5, p.maxMultiplier)) * 34))
                                        Text("\(Int(minMark))m")
                                            .font(.system(size: 9))
                                            .foregroundStyle(.secondary)
                                    }
                                    .frame(maxWidth: .infinity)
                                }
                            }
                            .frame(height: 50, alignment: .bottom)
                        }
                    }

                    // Quick 1-click preset switcher
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            presetPill("Off", target: .off, current: p.asConfig, limitId: lim.id)
                            presetPill("Gentle", target: .gentle, current: p.asConfig, limitId: lim.id)
                            presetPill("Balanced", target: .balanced, current: p.asConfig, limitId: lim.id)
                            presetPill("Strict", target: .strict, current: p.asConfig, limitId: lim.id)
                        }
                    }

                    // Sub-limits breakdown inside this limit
                    if let subs = lim.sublimits, !subs.isEmpty {
                        Divider()
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Sub-limits inside \(lim.name)").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                            ForEach(subs) { sub in
                                HStack(spacing: 8) {
                                    SiteIconView(domain: sub.domain, url: store.iconURL(for: sub.domain), size: 16)
                                    Text(ShomerFormat.siteName(sub.domain)).font(.caption.weight(.medium))
                                    ProgressView(value: sub.allowedSec > 0 ? min(1, sub.usedSec / sub.allowedSec) : 0)
                                        .tint(sub.status == "off" ? ShomerColors.warn : ShomerColors.brandColor(for: sub.domain))
                                    Text("\(ShomerFormat.hm(min(sub.usedSec, sub.allowedSec) / 60)) / \(ShomerFormat.hm(Double(sub.minutes)))")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .monospacedDigit()
                                }
                            }
                        }
                    }
                }
                .padding(18)
                .shomerGlass(cornerRadius: 20)
            }

            if !blockReasons.isEmpty || !paceEvents.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Enforcement & break activity").font(.headline)
                    if !blockReasons.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(blockReasons, id: \.key) { row in
                                    Text("\(row.label): \(row.count)")
                                        .font(.caption.weight(.semibold))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .shomerGlassPill()
                                }
                            }
                        }
                    }
                    ForEach(Array(paceEvents.enumerated()), id: \.offset) { idx, ev in
                        if idx > 0 { Divider() }
                        HStack(spacing: 10) {
                            Image(systemName: ev.kind == "cooldown" ? "cup.and.saucer.fill" : ev.kind == "limit" ? "hourglass.bottomhalf.filled" : "hand.raised.fill")
                                .foregroundStyle(ShomerColors.accent)
                            Text(ev.text).font(.subheadline)
                            Spacer()
                            Text(ShomerFormat.timeOf(ev.t)).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(18)
                .shomerGlass(cornerRadius: 20)
            }
        }
    }

    private func presetPill(_ title: String, target: PacingConfig, current: PacingConfig, limitId: String) -> some View {
        let active = (target.enabled == current.enabled) && (!target.enabled || (target.graceMinutes == current.graceMinutes && target.maxMultiplier == current.maxMultiplier && target.breakMinutes == current.breakMinutes))
        return Button(title) {
            Task { await store.act(.limitUpdate(id: limitId, pacing: target), ok: "Pacing: \(title)") }
        }
        .buttonStyle(.borderedProminent)
        .tint(active ? ShomerColors.accent : .gray.opacity(0.32))
        .controlSize(.regular)
    }

    private func multiplierAt(minutes m: Double, pacing p: PacingConfig) -> Double {
        guard p.enabled else { return 1.0 }
        let g = Double(p.graceMinutes)
        if m <= g { return 1.0 }
        let frac = min(1.0, (m - g) / Double(max(1, p.rampMinutes)))
        return 1.0 + frac * (p.maxMultiplier - 1.0)
    }

    private func zoneColorFor(fraction: Double, inGrace: Bool) -> Color {
        if inGrace { return Color(red: 0.44, green: 0.72, blue: 0.58) }
        if fraction < 0.75 { return Color(red: 0.85, green: 0.62, blue: 0.42) }
        return Color(red: 0.80, green: 0.45, blue: 0.47)
    }

    // MARK: - 3. Hourly & Circadian Rhythm

    private var hourlyCard: some View {
        let hourly = hourlyTotals()
        let maxH = max(1, hourly.max() ?? 1)
        let peakHr = hourly.enumerated().max(by: { $0.element < $1.element })?.offset ?? 0
        let activeH = selectedHour ?? peakHr

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Usage by hour of day").font(.headline)
                Spacer()
                Text("Peak: \(hourLabel(peakHr))")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ShomerColors.accent)
            }
            if hourly.allSatisfy({ $0 == 0 }) {
                Text("Not enough hourly data recorded yet.").font(.caption).foregroundStyle(.secondary)
            } else {
                HStack(alignment: .bottom, spacing: 3) {
                    ForEach(0..<24, id: \.self) { h in
                        let v = hourly[h]
                        let isSel = h == activeH
                        Button {
                            selectedHour = h
                        } label: {
                            VStack(spacing: 4) {
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .fill(isSel ? ShomerColors.accent : (h == peakHr ? Color(red: 0.82, green: 0.58, blue: 0.48) : ShomerColors.accent.opacity(v > 0 ? 0.55 : 0.12)))
                                    .frame(height: max(4, CGFloat(v) / CGFloat(maxH) * 120))
                                if h % 4 == 0 {
                                    Text("\(h == 0 ? "12a" : h < 12 ? "\(h)a" : h == 12 ? "12p" : "\(h - 12)p")")
                                        .font(.system(size: 9))
                                        .foregroundStyle(.secondary)
                                } else {
                                    Text(" ").font(.system(size: 9))
                                }
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(height: 145, alignment: .bottom)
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
        .padding(18)
        .shomerGlass(cornerRadius: 20)
    }

    private var rhythmCard: some View {
        let h = hourlyTotals()
        let morning = h[6..<12].reduce(0, +)
        let afternoon = h[12..<18].reduce(0, +)
        let evening = h[18..<23].reduce(0, +)
        let night = h[23..<24].reduce(0, +) + h[0..<6].reduce(0, +)
        let total = max(1, morning + afternoon + evening + night)

        let blocks = [
            ("Morning (6a–12p)", morning, Color(red: 0.48, green: 0.67, blue: 0.78)),
            ("Afternoon (12p–6p)", afternoon, Color(red: 0.45, green: 0.57, blue: 0.88)),
            ("Evening (6p–11p)", evening, Color(red: 0.62, green: 0.54, blue: 0.78)),
            ("Late night (11p–6a)", night, Color(red: 0.78, green: 0.56, blue: 0.62)),
        ]

        return VStack(alignment: .leading, spacing: 12) {
            Text("Circadian rhythm").font(.headline)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 155), spacing: 10)], spacing: 10) {
                ForEach(blocks, id: \.0) { label, mins, color in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(label).font(.caption).foregroundStyle(.secondary)
                        HStack(alignment: .firstTextBaseline) {
                            Text(ShomerFormat.hm(Double(mins))).font(.headline).monospacedDigit()
                            Spacer()
                            Text("\(Int((Double(mins) / Double(total) * 100).rounded()))%").font(.caption).foregroundStyle(.secondary)
                        }
                        ProgressView(value: Double(mins) / Double(total)).tint(color)
                    }
                    .padding(12)
                    .shomerInteractiveTile(cornerRadius: 14)
                }
            }
        }
        .padding(18)
        .shomerGlass(cornerRadius: 20)
    }

    // MARK: - 4. Sites & 28-Day Consistency Matrix

    private func whereTimeGoesCard(series: [SiteSeries], totals: [Int]) -> some View {
        let grandTotal = max(1, series.reduce(0) { $0 + $1.total })
        let topMax = max(1, series.map { $0.total }.max() ?? 1)

        return VStack(alignment: .leading, spacing: 12) {
            Text("Where the time goes").font(.headline)
            ForEach(series.sorted(by: { $0.total > $1.total })) { item in
                let share = Int((Double(item.total) / Double(grandTotal) * 100).rounded())
                let activeDays = item.values.filter { $0 > 0 }.count
                let peakDay = item.values.max() ?? 0
                HStack(spacing: 10) {
                    SiteIconView(domain: item.site, url: store.iconURL(for: item.site), size: 22)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(item.name).font(.subheadline.weight(.medium))
                            Text("\(share)%").font(.caption2).foregroundStyle(.secondary)
                            Spacer()
                            Text("Peak \(ShomerFormat.hm(Double(peakDay))) · \(activeDays)/\(period)d · \(ShomerFormat.hm(Double(item.total) / Double(period)))/day")
                                .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                        }
                        ProgressView(value: Double(item.total) / Double(topMax))
                            .tint(item.color)
                    }
                }
            }
        }
        .padding(18)
        .shomerGlass(cornerRadius: 20)
    }

    private var habitConsistencyCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("28-day limit consistency").font(.headline)
                Spacer()
                Text("Blue = within limits · Warm = over").font(.caption).foregroundStyle(.secondary)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 6) {
                ForEach(0..<28, id: \.self) { idx in
                    let within = dayWithinLimits(historyIdx: idx)
                    let used = snap.config.limits.reduce(0) { $0 + (snap.history[$1.id]?[safe: idx] ?? 0) }
                    Button {
                        withAnimation(.shomer) {
                            period = 28
                            selectedOffset = 27 - idx
                            mode = "daily"
                        }
                    } label: {
                        VStack(spacing: 2) {
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(used == 0 ? Color.primary.opacity(0.08) : (within ? ShomerColors.accent.opacity(0.65) : ShomerColors.warn.opacity(0.65)))
                                .frame(height: 24)
                            Text(dayLabelShort(offsetFromEnd: 27 - idx))
                                .font(.system(size: 9))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                    .help("\(fullDayLabel(offsetFromEnd: 27 - idx)): \(ShomerFormat.hm(Double(used)))")
                }
            }
        }
        .padding(18)
        .shomerGlass(cornerRadius: 20)
    }

    // MARK: - Helpers

    private func statCard(title: String, value: String, foot: String, footColor: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title2.bold()).monospacedDigit()
            Text(foot).font(.caption2.weight(.medium)).foregroundStyle(footColor)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .shomerInteractiveTile(cornerRadius: 18)
    }

    private struct SiteSeries: Identifiable {
        let id: String
        let name: String
        let site: String
        let color: Color
        let values: [Int]
        var total: Int { values.reduce(0, +) }
    }

    private func buildSeries() -> [SiteSeries] {
        let start = max(0, 28 - period)
        if let sh = snap.siteHistory {
            var uniqueSites: [String] = []
            var seen = Set<String>()
            for l in snap.config.limits {
                for s in l.sites where seen.insert(s).inserted {
                    uniqueSites.append(s)
                }
            }
            return uniqueSites.map { s in
                let arr = sh[s] ?? Array(repeating: 0, count: 28)
                return SiteSeries(id: s, name: ShomerFormat.siteName(s), site: s, color: ShomerColors.brandColor(for: s), values: Array(arr.dropFirst(start)))
            }
        }
        return snap.config.limits.map { l in
            let arr = snap.history[l.id] ?? Array(repeating: 0, count: 28)
            return SiteSeries(id: l.id, name: l.name, site: l.sites.first ?? "", color: ShomerColors.brandColor(for: l.sites.first ?? l.id), values: Array(arr.dropFirst(start)))
        }
    }

    private func dayWithinLimits(historyIdx idx: Int) -> Bool {
        snap.config.limits.allSatisfy { (snap.history[$0.id]?[safe: idx] ?? 0) <= $0.minutes }
    }

    private func currentCleanStreak() -> Int {
        var streak = 0
        for idx in stride(from: 27, through: 0, by: -1) {
            if dayWithinLimits(historyIdx: idx) { streak += 1 }
            else { break }
        }
        return streak
    }

    private func reasonCounts() -> [(key: String, label: String, count: Int)] {
        let labels = ["limit": "Daily limit", "sublimit": "Site cap", "cooldown": "Session break", "focus": "Focus", "quiet": "Quiet hours", "always": "Always blocked", "schedule": "Scheduled"]
        var counts: [String: Int] = [:]
        for ev in snap.events where ev.kind == "blocked" {
            let r = ev.reason ?? "always"
            counts[r, default: 0] += 1
        }
        return counts.sorted { $0.value > $1.value }.map { ($0.key, labels[$0.key] ?? $0.key.capitalized, $0.value) }
    }

    private func hourlyTotals() -> [Int] {
        var totals = Array(repeating: 0, count: 24)
        guard let heat = snap.heat else { return totals }
        for row in heat {
            for h in 0..<min(24, row.count) { totals[h] += row[h] }
        }
        return totals
    }

    private func hourLabel(_ h: Int) -> String {
        if h == 0 { return "12:00 AM" }
        if h < 12 { return "\(h):00 AM" }
        if h == 12 { return "12:00 PM" }
        return "\(h - 12):00 PM"
    }

    private func dayLabel(offsetFromEnd: Int) -> String {
        let d = Date(timeIntervalSince1970: snap.now / 1000.0 - Double(offsetFromEnd) * 86400)
        let df = DateFormatter()
        df.dateFormat = period > 14 ? "d" : "E"
        return df.string(from: d)
    }

    private func dayLabelShort(offsetFromEnd: Int) -> String {
        let d = Date(timeIntervalSince1970: snap.now / 1000.0 - Double(offsetFromEnd) * 86400)
        let df = DateFormatter()
        df.dateFormat = "d"
        return df.string(from: d)
    }

    private func fullDayLabel(offsetFromEnd: Int) -> String {
        let d = Date(timeIntervalSince1970: snap.now / 1000.0 - Double(offsetFromEnd) * 86400)
        let df = DateFormatter()
        df.dateFormat = "EEEE, MMM d"
        return df.string(from: d)
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
