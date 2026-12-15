import SwiftUI

public struct MacTodayView: View {
    @Environment(MacStore.self) private var store
    public let snap: ShomerSnapshot
    public var availableWidth: CGFloat = 700

    @State private var showFocusSheet = false
    @State private var showNewLimit = false
    @State private var editingLimit: LimitConfig?

    public init(snap: ShomerSnapshot, availableWidth: CGFloat = 700) {
        self.snap = snap
        self.availableWidth = availableWidth
    }

    public var body: some View {
        let w = availableWidth
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header(narrow: w < 460)
                topBanners
                summaryRow(availableWidth: w)
                limitsGrid
            }
            .shomerGlassContainer(spacing: 14)
            .padding(.horizontal, w < 460 ? 14 : 22)
            .padding(.top, w < 460 ? 10 : 14)
            .padding(.bottom, 22)
        }
        .sheet(isPresented: $showFocusSheet) { MacFocusSheet(limits: snap.config.limits) }
        .sheet(isPresented: $showNewLimit) { MacLimitEditorSheet(snap: snap, existing: nil) }
        .sheet(item: $editingLimit) { lim in MacLimitEditorSheet(snap: snap, existing: lim) }
    }

    @ViewBuilder
    private func header(narrow: Bool) -> some View {
        if narrow {
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(Date().formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                        .font(.caption2).foregroundStyle(.secondary)
                    Text("Today").font(.title2.bold())
                }
                Spacer()
                HStack(spacing: 8) {
                    if snap.state.focus == nil && !snap.isManagedOff("focus") {
                        Button("Focus") { showFocusSheet = true }
                            .buttonStyle(.bordered)
                    }
                    Button("+ Limit") { showNewLimit = true }
                        .buttonStyle(.borderedProminent)
                }
            }
        } else {
            HStack(alignment: .bottom) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(Date().formatted(.dateTime.weekday(.wide).month(.wide).day()))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Text("Today")
                        .font(.largeTitle.bold())
                }
                Spacer()
                HStack(spacing: 10) {
                    if snap.state.focus == nil && !snap.isManagedOff("focus") {
                        Button("Focus") { showFocusSheet = true }
                            .buttonStyle(.bordered)
                            .controlSize(.large)
                    }
                    Button("+ Add limit") { showNewLimit = true }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                }
            }
        }
    }

    @ViewBuilder
    private var topBanners: some View {
        if let f = snap.state.focus {
            HStack(spacing: 14) {
                Image(systemName: "scope")
                    .font(.title2)
                    .foregroundStyle(ShomerColors.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Focus").font(.headline)
                    Text("Every limited site is blocked until \(ShomerFormat.timeOf(f.end))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    let leftMs = f.end - ctx.date.timeIntervalSince1970 * 1000
                    Text(ShomerFormat.clock(leftMs))
                        .font(.title2.bold())
                        .monospacedDigit()
                }
                Button("End early") {
                    Task { await store.act(.focusEnd()) }
                }
                .buttonStyle(.bordered)
            }
            .padding(16)
            .background(ShomerColors.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        } else if let q = snap.state.quiet {
            HStack(spacing: 14) {
                Image(systemName: "moon.fill").foregroundStyle(ShomerColors.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Quiet hours").font(.headline)
                    Text("Limited sites are blocked until \(ShomerFormat.timeOf(q.until))")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(16)
            .background(ShomerColors.accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }

        ForEach(snap.pending) { p in
            HStack(spacing: 12) {
                Image(systemName: "clock.fill").foregroundStyle(ShomerColors.warn)
                VStack(alignment: .leading, spacing: 2) {
                    Text(p.summary).font(.subheadline.weight(.semibold))
                    Text(p.ready == true ? "Ready. Apply with the password" : "Waiting until \(ShomerFormat.untilText(p.applyAt))")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if p.ready == true {
                    Button("Apply") { Task { await store.act(.pendingApply(id: p.id)) } }
                        .buttonStyle(.borderedProminent)
                }
                Button("Cancel") { Task { await store.act(.pendingCancel(id: p.id), ok: "Cancelled") } }
                    .buttonStyle(.bordered)
            }
            .padding(14)
            .background(ShomerColors.warn.opacity(0.11), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
    }

    private func summaryRow(availableWidth: CGFloat) -> some View {
        let sideBySide = availableWidth >= 700
        let live = LiveNowCard(snap: snap, tracker: store.live, compact: availableWidth < 460) { store.iconURL(for: $0) }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .shomerInteractiveTile(cornerRadius: 20)
            .onTapGesture {
                if let id = snap.live?.session?.id, let lim = snap.config.limits.first(where: { $0.id == id }) {
                    editingLimit = lim
                }
            }
        let ent = EntertainmentTodayCard(snap: snap, tracker: store.live, goal: store.prefs.goal, compact: availableWidth < 460)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .shomerGlass(cornerRadius: 20)

        return Group {
            if sideBySide {
                HStack(alignment: .top, spacing: 14) {
                    live
                    ent
                }
                .fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(spacing: 12) {
                    live
                    ent
                }
            }
        }
    }

    private var limitsGrid: some View {
        VStack(alignment: .leading, spacing: 12) {
            if snap.state.limits.isEmpty {
                VStack(spacing: 10) {
                    ShomerMarkView(isOpen: true, style: store.prefs.animStyle)
                        .frame(height: 54)
                    Text("No limits yet").font(.title3.bold())
                    Text("Pick a site and how many minutes it gets each day.").font(.callout).foregroundStyle(.secondary)
                    Button("+ Add your first limit") { showNewLimit = true }
                        .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity)
                .padding(34)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            } else {
                ForEach(snap.state.limits) { lim in
                    MacLimitCard(
                        limit: lim,
                        nextReset: snap.state.nextReset,
                        counting: snap.live?.session?.id == lim.id && snap.live?.counting == true,
                        history: (snap.history[lim.id] ?? []).suffix(7),
                        onAddMinutes: { m in Task { await store.act(.limitExtend(id: lim.id, minutes: m)) } },
                        onEdit: { editingLimit = snap.config.limits.first(where: { $0.id == lim.id }) }
                    )
                }
            }
        }
    }
}

private struct MacLimitCard: View {
    @Environment(MacStore.self) private var store
    let limit: LimitStatus
    let nextReset: Double
    var counting = false
    let history: ArraySlice<Int>
    let onAddMinutes: (Int) -> Void
    let onEdit: () -> Void

    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                SiteIconView(domain: limit.sites.first ?? "", url: store.iconURL(for: limit.sites.first ?? ""), size: 28)
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(limit.name).font(.headline)
                        if counting {
                            Circle().fill(ShomerColors.ok).frame(width: 7, height: 7).help("Counting now")
                        }
                        if limit.sites.count > 1 {
                            Text("· \(limit.sites.count) sites").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("\(ShomerFormat.hm(min(limit.usedSec, limit.allowedSec) / 60)) / \(ShomerFormat.hm(limit.allowedSec / 60))")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    ProgressView(value: limit.allowedSec > 0 ? min(1, limit.usedSec / limit.allowedSec) : 0)
                        .tint(ShomerColors.barColor(status: limit.status))
                }
                if let p = limit.pacing, p.enabled, p.multiplier > 1.05 {
                    PacingPill(pacing: p)
                }
                LimitChip(limit: limit, nextReset: nextReset)
            }
            .contentShape(Rectangle())
            .onTapGesture {
                withAnimation(.shomer) { expanded.toggle() }
            }

            if let subs = limit.sublimits, !subs.isEmpty {
                HStack(spacing: 8) {
                    ForEach(subs) { sub in
                        HStack(spacing: 5) {
                            SiteIconView(domain: sub.domain, url: store.iconURL(for: sub.domain), size: 14)
                            Text("\(ShomerFormat.siteName(sub.domain)) \(ShomerFormat.hm(min(sub.usedSec, sub.allowedSec) / 60))/\(ShomerFormat.hm(Double(sub.minutes)))")
                                .font(.caption.weight(.medium))
                                .monospacedDigit()
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(
                            sub.status == "off" ? ShomerColors.warn.opacity(0.16) : Color.primary.opacity(0.06),
                            in: Capsule()
                        )
                    }
                }
            }

            if expanded {
                HStack(alignment: .bottom, spacing: 18) {
                    let vals = Array(history)
                    let mx = max(limit.minutes, vals.max() ?? 1, 1)
                    HStack(alignment: .bottom, spacing: 4) {
                        ForEach(vals.indices, id: \.self) { i in
                            let m = vals[i]
                            RoundedRectangle(cornerRadius: 3)
                                .fill(i == vals.count - 1 ? ShomerColors.accent : (m >= limit.minutes ? ShomerColors.warn : ShomerColors.accent.opacity(0.35)))
                                .frame(width: 11, height: max(4, CGFloat(m) / CGFloat(mx) * 38))
                        }
                    }
                    Spacer()
                    Button("+5 min") { onAddMinutes(5) }.buttonStyle(.bordered).controlSize(.large)
                    Button("+15 min") { onAddMinutes(15) }.buttonStyle(.bordered).controlSize(.large)
                    Button("Edit") { onEdit() }.buttonStyle(.bordered).controlSize(.large)
                }
                .padding(.top, 4)
            }
        }
        .padding(16)
        .shomerInteractiveTile(cornerRadius: 18)
    }
}

struct MacFocusSheet: View {
    @Environment(MacStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let limits: [LimitConfig]
    @State private var mode = "duration" // "duration" | "until"
    @State private var minutes: Double = 60
    @State private var customText = "60"
    @State private var targetDate = Calendar.current.date(byAdding: .hour, value: 1, to: .now) ?? .now

    private var resolvedUntil: Date {
        let cal = Calendar.current
        let comps = cal.dateComponents([.hour, .minute], from: targetDate)
        let now = Date()
        var candidate = cal.nextDate(after: now, matching: comps, matchingPolicy: .nextTime, direction: .forward) ?? now.addingTimeInterval(3600)
        if candidate.timeIntervalSince(now) < 60 {
            candidate = cal.date(byAdding: .day, value: 1, to: candidate) ?? candidate
        }
        return candidate
    }

    private var activeEndDate: Date {
        mode == "until" ? resolvedUntil : Date().addingTimeInterval(max(3.0, minutes * 60.0))
    }

    private var activeMinutes: Double {
        if mode == "until" { return max(0.05, min(1440.0, activeEndDate.timeIntervalSinceNow / 60.0)) }
        return max(0.05, min(1440.0, minutes))
    }

    private func formatDur(_ mins: Double) -> String {
        let s = max(1, Int((mins * 60).rounded()))
        if s < 60 { return "\(s)s" }
        let m = s / 60, rem = s % 60
        return rem == 0 ? ShomerFormat.hm(Double(m)) : "\(m)m \(rem)s"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Focus").font(.title2.bold())
                Spacer()
                HStack(spacing: 4) {
                    ForEach([("duration", "Duration"), ("until", "Until time")], id: \.0) { k, title in
                        let sel = mode == k
                        Button {
                            mode = k
                        } label: {
                            Text(title)
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .foregroundStyle(sel ? .white : .secondary)
                                .background(sel ? ShomerColors.accent : Color.clear, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(3)
                .background(Color.primary.opacity(0.06), in: Capsule())
            }

            let endMs = activeEndDate.timeIntervalSince1970 * 1000
            Text("Blocks every limited site until \(ShomerFormat.untilText(endMs)) (\(formatDur(activeMinutes))).")
                .foregroundStyle(.secondary)

            if mode == "duration" {
                HStack(spacing: 8) {
                    ForEach([25.0, 45.0, 60.0, 120.0, 240.0], id: \.self) { m in
                        let sel = abs(minutes - m) < 0.01
                        Button(ShomerFormat.hm(m)) {
                            minutes = m
                            customText = "\(Int(m))"
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(sel ? ShomerColors.accent : .gray.opacity(0.32))
                    }
                }

                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Custom minutes").font(.subheadline.weight(.medium))
                        Text("Decimal for seconds (e.g. 0.5 = 30s)").font(.caption2).foregroundStyle(.secondary)
                    }
                    Spacer()
                    TextField("Minutes", text: $customText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 72)
                        .multilineTextAlignment(.trailing)
                        .onChange(of: customText) { _, val in
                            let norm = val.replacingOccurrences(of: ",", with: ".")
                            var seenDot = false
                            let filtered = norm.filter { ch in
                                if ch.isNumber { return true }
                                if ch == "." && !seenDot { seenDot = true; return true }
                                return false
                            }
                            if filtered != val { customText = filtered }
                            if let n = Double(filtered), n >= 0.05, n <= 1440 {
                                minutes = n
                            }
                        }
                    Stepper("", value: Binding(
                        get: { max(1, Int(minutes.rounded())) },
                        set: { minutes = Double($0); customText = "\($0)" }
                    ), in: 1...720, step: 1)
                    .labelsHidden()
                }
                .padding(12)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else {
                HStack {
                    Text("Focus until").font(.subheadline.weight(.medium))
                    Spacer()
                    DatePicker("", selection: $targetDate, displayedComponents: .hourAndMinute)
                        .labelsHidden()
                }
                .padding(12)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))

                HStack(spacing: 8) {
                    Button("Next hour") {
                        let cal = Calendar.current
                        var c = cal.dateComponents([.year, .month, .day, .hour], from: .now)
                        c.hour = (c.hour ?? 0) + 1
                        if let d = cal.date(from: c) { targetDate = d }
                    }
                    .buttonStyle(.bordered)
                    Button("9:00 PM") {
                        if let d = Calendar.current.date(bySettingHour: 21, minute: 0, second: 0, of: .now) {
                            targetDate = d
                        }
                    }
                    .buttonStyle(.bordered)
                    Button("11:00 PM") {
                        if let d = Calendar.current.date(bySettingHour: 23, minute: 0, second: 0, of: .now) {
                            targetDate = d
                        }
                    }
                    .buttonStyle(.bordered)
                }
            }

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Start") {
                    let untilMs = mode == "until" ? activeEndDate.timeIntervalSince1970 * 1000 : nil
                    let mins = activeMinutes
                    dismiss()
                    Task { await store.act(.focusStart(minutes: mins, untilMs: untilMs)) }
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(24)
        .frame(width: 420)
    }
}
