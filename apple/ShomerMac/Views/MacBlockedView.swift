import SwiftUI

public struct MacBlockedView: View {
    @Environment(MacStore.self) private var store
    public let snap: ShomerSnapshot
    public var availableWidth: CGFloat = 700
    @State private var domainInput = ""
    @State private var editingWindow: BlockedRule?

    private static let popular = [
        "reddit.com", "x.com", "tiktok.com", "youtube.com",
        "instagram.com", "twitch.tv", "netflix.com"
    ]

    public init(snap: ShomerSnapshot, availableWidth: CGFloat = 700) {
        self.snap = snap
        self.availableWidth = availableWidth
    }

    public var body: some View {
        let narrow = availableWidth < 460
        let existing = Set(snap.config.blocked.map { $0.domain.lowercased() })
        let suggestions = Self.popular.filter { !existing.contains($0) }
        let blockedEvents = snap.events.filter { $0.kind == "blocked" }.prefix(8)

        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("In every browser, on any network").font(narrow ? .caption : .subheadline).foregroundStyle(.secondary)
                    Text("Blocked sites").font(narrow ? .title2.bold() : .largeTitle.bold())
                }

                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        TextField("example.com", text: $domainInput)
                            .textFieldStyle(.roundedBorder)
                            .onSubmit { blockInput() }
                        Button("Block") { blockInput() }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.large)
                    }
                    if !suggestions.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(suggestions, id: \.self) { site in
                                    Button("+ \(ShomerFormat.siteName(site))") {
                                        Task { await store.act(.blockAdd(domain: site), ok: "\(site) is blocked") }
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                }
                            }
                        }
                    }
                }
                .padding(16)
                .shomerGlass(cornerRadius: 18)

                VStack(spacing: 0) {
                    if snap.config.blocked.isEmpty {
                        Text("Nothing blocked yet.").foregroundStyle(.secondary).padding(16)
                    } else {
                        ForEach(Array(snap.config.blocked.enumerated()), id: \.element.id) { idx, b in
                            if idx > 0 { Divider() }
                            HStack(spacing: 12) {
                                SiteIconView(domain: b.domain, url: store.iconURL(for: b.domain))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(ShomerFormat.siteName(b.domain)).font(.headline)
                                    Text(windowLabel(b.window))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if !snap.isManagedOff("blocked") {
                                    Button("Schedule") { editingWindow = b }
                                        .buttonStyle(.bordered)
                                }
                                Button("Remove") {
                                    Task { await store.act(.blockRemove(id: b.id), ok: "\(b.domain) unblocked") }
                                }
                                .buttonStyle(.bordered)
                            }
                            .padding(14)
                        }
                    }
                }
                .shomerGlass(cornerRadius: 18)

                if let note = snap.managed?.blocked {
                    Text(note).font(.caption).foregroundStyle(.secondary)
                }

                if !blockedEvents.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Recently blocked visits").font(.caption).foregroundStyle(.secondary)
                        VStack(spacing: 0) {
                            ForEach(Array(blockedEvents.enumerated()), id: \.offset) { idx, ev in
                                if idx > 0 { Divider() }
                                HStack(spacing: 10) {
                                    if let host = ev.host {
                                        SiteIconView(domain: host, url: store.iconURL(for: host), size: 22)
                                    }
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(ev.text).font(.subheadline)
                                        Text(ShomerFormat.timeOf(ev.t)).font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                }
                                .padding(12)
                            }
                        }
                        .shomerGlass(cornerRadius: 16)
                    }
                }
            }
            .shomerGlassContainer(spacing: 14)
            .padding(.horizontal, narrow ? 14 : 22)
            .padding(.top, narrow ? 10 : 14)
            .padding(.bottom, 22)
        }
        .sheet(item: $editingWindow) { rule in
            MacBlockWindowSheet(rule: rule)
        }
    }

    private func windowLabel(_ w: TimeWindow?) -> String {
        guard let w else { return "Always" }
        let d = w.days.count == 7 ? "Every day" : ShomerFormat.daysText(w.days)
        return "\(d) · \(w.from) to \(w.to)"
    }

    private func blockInput() {
        let low = domainInput.lowercased()
        if low.contains("youtube.com/shorts") || low.contains("youtube.com/source") {
            store.showToast("YouTube Shorts are redirected to youtube.com automatically without blocking all of YouTube.")
            return
        }
        guard let d = ShomerFormat.normalizeDomain(domainInput) else {
            store.showToast("Type a site like example.com")
            return
        }
        domainInput = ""
        Task { await store.act(.blockAdd(domain: d), ok: "\(d) is blocked") }
    }
}

private struct MacBlockWindowSheet: View {
    @Environment(MacStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let rule: BlockedRule

    @State private var scheduled: Bool
    @State private var fromTime: Date
    @State private var toTime: Date
    @State private var days: Set<Int>

    private static let dayNames = [(0, "S"), (1, "M"), (2, "T"), (3, "W"), (4, "T"), (5, "F"), (6, "S")]

    init(rule: BlockedRule) {
        self.rule = rule
        _scheduled = State(initialValue: rule.window != nil)
        _fromTime = State(initialValue: Self.parseHM(rule.window?.from ?? "09:00"))
        _toTime = State(initialValue: Self.parseHM(rule.window?.to ?? "17:00"))
        _days = State(initialValue: Set(rule.window?.days ?? [1, 2, 3, 4, 5]))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(ShomerFormat.siteName(rule.domain)).font(.title2.bold())
            Toggle("Block only during scheduled hours", isOn: $scheduled)

            if scheduled {
                HStack(spacing: 14) {
                    DatePicker("From", selection: $fromTime, displayedComponents: .hourAndMinute)
                    DatePicker("To", selection: $toTime, displayedComponents: .hourAndMinute)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Days").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    HStack(spacing: 6) {
                        ForEach(Self.dayNames, id: \.0) { idx, lbl in
                            Button(lbl) {
                                if days.contains(idx) {
                                    if days.count > 1 { days.remove(idx) }
                                } else {
                                    days.insert(idx)
                                }
                            }
                            .buttonStyle(.bordered)
                            .tint(days.contains(idx) ? ShomerColors.accent : .secondary)
                        }
                    }
                }
            } else {
                Text("Blocked 24 hours a day unless scheduled.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Save") {
                    let win: TimeWindow? = scheduled ? TimeWindow(
                        days: days.sorted(),
                        from: Self.formatHM(fromTime),
                        to: Self.formatHM(toTime)
                    ) : nil
                    dismiss()
                    Task { await store.act(.blockUpdate(id: rule.id, window: .some(win)), ok: "Schedule saved") }
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(24)
        .frame(width: 400)
    }

    private static func parseHM(_ hm: String) -> Date {
        let parts = hm.split(separator: ":").compactMap { Int($0) }
        var comps = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        comps.hour = parts.first ?? 9
        comps.minute = parts.dropFirst().first ?? 0
        return Calendar.current.date(from: comps) ?? Date()
    }

    private static func formatHM(_ date: Date) -> String {
        let comps = Calendar.current.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", comps.hour ?? 9, comps.minute ?? 0)
    }
}

public struct MacAdultView: View {
    @Environment(MacStore.self) private var store
    public let snap: ShomerSnapshot
    public var availableWidth: CGFloat = 700

    public init(snap: ShomerSnapshot, availableWidth: CGFloat = 700) {
        self.snap = snap
        self.availableWidth = availableWidth
    }

    public var body: some View {
        let narrow = availableWidth < 460
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(snap.managed?.adult?.small ?? "Protection").font(narrow ? .caption : .subheadline).foregroundStyle(.secondary)
                    Text("Adult filter").font(narrow ? .title2.bold() : .largeTitle.bold())
                }

                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Block adult websites").font(.headline)
                        Text(snap.managed?.adult?.text ?? "Filtered by Cloudflare for Families inside your browsers.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if snap.isManagedOff("adult") {
                        Text(snap.config.adult.on ? "Always on" : "Off")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10).padding(.vertical, 5)
                            .background(ShomerColors.accent.opacity(0.14), in: Capsule())
                            .foregroundStyle(ShomerColors.accent)
                    } else {
                        Toggle("", isOn: Binding(
                            get: { snap.config.adult.on },
                            set: { v in Task { await store.act(.adultSet(on: v)) } }
                        ))
                        .labelsHidden()
                    }
                }
                .padding(18)
                .shomerGlass(cornerRadius: 18)

                if let rows = snap.managed?.adult?.rows, !rows.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(rows.indices, id: \.self) { i in
                            if i > 0 { Divider() }
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(rows[i].first ?? "").font(.headline)
                                    Text(rows[i].dropFirst().first ?? "").font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                            }
                            .padding(14)
                        }
                    }
                    .shomerGlass(cornerRadius: 18)
                }
            }
            .padding(.horizontal, narrow ? 14 : 22)
            .padding(.top, narrow ? 10 : 14)
            .padding(.bottom, 22)
        }
    }
}
