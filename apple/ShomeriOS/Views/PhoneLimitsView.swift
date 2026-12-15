import SwiftUI

/// Everything Shomer enforces on the Mac: daily limits, blocked sites, quiet hours and the adult filter.
/// Tightening applies at once from the phone; loosening follows the Mac's rules and says so where it applies.
struct PhoneLimitsView: View {
    @Environment(PhoneStore.self) private var store
    let snap: ShomerSnapshot

    @State private var showAdd = false
    @State private var showBlock = false
    @State private var showQuiet = false
    @State private var editing: LimitConfig?
    @State private var confirmUnblock: BlockedRule?

    var body: some View {
        NavigationStack {
            List {
                limitsSection
                blockedSection
                quietSection
                adultSection
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .shomerPage("Limits")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { showAdd = true } label: { Label("Add a limit", systemImage: "timer") }
                        Button { showBlock = true } label: { Label("Block a site", systemImage: "nosign") }
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel("Add a limit or block a site")
                }
            }
            .refreshable { await store.refresh() }
            .sheet(isPresented: $showAdd) { PhoneAddLimitSheet(snap: snap) }
            .sheet(isPresented: $showBlock) { PhoneBlockSiteSheet(snap: snap) }
            .sheet(isPresented: $showQuiet) { PhoneQuietSheet(quiet: snap.config.quiet) }
            .sheet(item: $editing) { lim in PhoneLimitEditorSheet(snap: snap, limit: lim) }
            .confirmationDialog(confirmUnblock.map { "Unblock \($0.domain)?" } ?? "", isPresented: Binding(
                get: { confirmUnblock != nil }, set: { if !$0 { confirmUnblock = nil } }
            ), titleVisibility: .visible) {
                if let b = confirmUnblock {
                    Button("Unblock", role: .destructive) {
                        Task { await store.act(.blockRemove(id: b.id), ok: "\(b.domain) unblocked") }
                    }
                }
            }
        }
    }

    // MARK: - Limits

    private var limitsSection: some View {
        Section {
            if snap.config.limits.isEmpty {
                Button { showAdd = true } label: {
                    Label("Add your first limit", systemImage: "plus.circle.fill")
                }
            }
            ForEach(snap.config.limits) { lim in
                let st = snap.state.limits.first { $0.id == lim.id }
                Button { editing = lim } label: { limitRow(lim, status: st) }
                    .buttonStyle(.plain)
            }
        } header: {
            Text("Daily limits")
        } footer: {
            Text(snap.managed?.phoneNote ?? "Tap a limit to change it. Less time applies at once.")
        }
    }

    private func limitRow(_ lim: LimitConfig, status: LimitStatus?) -> some View {
        HStack(spacing: 12) {
            SiteIconView(domain: lim.sites.first ?? "", url: store.iconURL(for: lim.sites.first ?? ""), size: 30)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(lim.name).font(.body.weight(.semibold))
                    if lim.isTrial { TrialBadge() }
                }
                Text(meta(lim)).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                Text(ShomerFormat.hm(Double(lim.minutes)) + "/day").font(.subheadline.weight(.semibold)).monospacedDigit()
                if let status {
                    Text("\(ShomerFormat.hm(min(status.usedSec, status.allowedSec) / 60)) today")
                        .font(.caption2).foregroundStyle(.secondary).monospacedDigit()
                }
            }
            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
        }
        .contentShape(Rectangle())
    }

    private func meta(_ lim: LimitConfig) -> String {
        var parts: [String] = []
        parts.append(lim.isApp ? "Mac app" + (lim.sites.isEmpty ? "" : " + \(lim.sites.joined(separator: ", "))") : lim.sites.map(ShomerFormat.siteName).joined(separator: ", "))
        if lim.days.count < 7 { parts.append(ShomerFormat.daysText(lim.days)) }
        for (d, m) in (lim.sublimits ?? [:]).sorted(by: { $0.key < $1.key }) { parts.append("\(ShomerFormat.siteName(d)) up to \(ShomerFormat.hm(Double(m)))") }
        if lim.pacing?.enabled == true { parts.append("Pacing on") }
        return parts.joined(separator: " · ")
    }

    // MARK: - Blocked sites

    private var blockedSection: some View {
        Section {
            ForEach(snap.config.blocked) { b in
                HStack(spacing: 12) {
                    SiteIconView(domain: b.domain, url: store.iconURL(for: b.domain), size: 26)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ShomerFormat.siteName(b.domain)).font(.body.weight(.medium))
                        Text(windowLabel(b.window, on: b.on)).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .swipeActions(edge: .trailing) {
                    if store.canLoosen() {
                        Button("Unblock", role: .destructive) { confirmUnblock = b }
                    }
                }
            }
            Button { showBlock = true } label: {
                Label("Block a site", systemImage: "nosign")
            }
        } header: {
            Text("Blocked sites")
        } footer: {
            Text(blockedFooter)
        }
    }

    private var blockedFooter: String {
        var parts = ["Blocked in every browser on \(snap.config.deviceName)."]
        if let sealed = snap.managed?.blocked { parts.append(sealed) }
        if !snap.config.blocked.isEmpty {
            parts.append(store.canLoosen() ? "Swipe left to unblock." : "Unblocking needs the password, on \(snap.config.deviceName).")
        }
        return parts.joined(separator: " ")
    }

    private func windowLabel(_ w: TimeWindow?, on: Bool) -> String {
        guard on else { return "Paused" }
        guard let w else { return "Always" }
        return "\(w.days.count == 7 ? "Every day" : ShomerFormat.daysText(w.days)) · \(w.from) to \(w.to)"
    }

    // MARK: - Quiet hours

    private var quietSection: some View {
        Section {
            let q = snap.config.quiet
            Button {
                if snap.managed == nil { showQuiet = true }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "moon.fill").foregroundStyle(ShomerColors.accent).frame(width: 26)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(snap.managed?.quiet?.title ?? "Quiet hours").font(.body.weight(.medium))
                        Text(snap.managed?.quiet?.text ?? (q.on ? "Every limited site is blocked from \(q.from) to \(q.to)." : "Off. Turn on to block limited sites overnight."))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if snap.managed == nil {
                        Text(q.on ? "On" : "Off").foregroundStyle(.secondary)
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } header: {
            Text("Quiet hours")
        } footer: {
            if snap.managed != nil { Text("The curfew changes on \(snap.config.deviceName).") }
        }
    }

    // MARK: - Adult filter

    private var adultSection: some View {
        Section {
            if snap.isManagedOff("adult") || snap.managed != nil {
                HStack(spacing: 12) {
                    Image(systemName: "shield.lefthalf.filled").foregroundStyle(ShomerColors.accent).frame(width: 26)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Adult filter").font(.body.weight(.medium))
                        Text(snap.managed?.adult?.text ?? (snap.config.adult.on ? "On" : "Off")).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(snap.managed?.adult?.small ?? (snap.config.adult.on ? "On" : "Off")).foregroundStyle(.secondary)
                }
            } else {
                Toggle(isOn: Binding(
                    get: { snap.config.adult.on },
                    set: { v in Task { await store.act(.adultSet(on: v), ok: v ? "Adult filter on" : "Adult filter off") } }
                )) {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Adult filter")
                            Text("Filtered by Cloudflare for Families in every browser.").font(.caption).foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: "shield.lefthalf.filled").foregroundStyle(ShomerColors.accent)
                    }
                }
            }
        }
    }
}

// MARK: - Change a limit

/// One sheet for every limit: site limits get minutes, days, sub-limits, pacing and removal; app limits (Stremio)
/// get the app editor. As you change a value it says whether it applies now or needs the password.
struct PhoneLimitEditorSheet: View {
    @Environment(PhoneStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let snap: ShomerSnapshot
    let limit: LimitConfig

    @State private var name: String
    @State private var minutes: Int
    @State private var days: Set<Int>
    @State private var sublimits: [String: Int]
    @State private var pacing: PacingConfig
    @State private var confirmRemove = false

    private static let dayNames = [(0, "S"), (1, "M"), (2, "T"), (3, "W"), (4, "T"), (5, "F"), (6, "S")]

    init(snap: ShomerSnapshot, limit: LimitConfig) {
        self.snap = snap
        self.limit = limit
        _name = State(initialValue: limit.name)
        _minutes = State(initialValue: limit.minutes)
        _days = State(initialValue: Set(limit.days))
        _sublimits = State(initialValue: limit.sublimits ?? [:])
        _pacing = State(initialValue: limit.pacing ?? .off)
    }

    var body: some View {
        if limit.isApp {
            AppLimitEditor(limit: limit, status: snap.state.limits.first { $0.id == limit.id }) { cmd, ok in await store.act(cmd, ok: ok) }
                .presentationDetents([.medium, .large])
        } else {
            siteEditor
        }
    }

    private var command: ShomerCommand {
        var clean: [String: Int] = [:]
        for d in limit.sites { if let v = sublimits[d], v > 0 { clean[d] = min(minutes, v) } }
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        return .limitUpdate(id: limit.id, name: trimmed != limit.name && !trimmed.isEmpty ? trimmed : nil, minutes: minutes,
                            days: snap.isManagedOff("limit.days") ? nil : days.sorted(), sublimits: clean, pacing: pacing)
    }

    private var changed: Bool {
        name != limit.name || minutes != limit.minutes || days != Set(limit.days) || sublimits != (limit.sublimits ?? [:]) || pacing != (limit.pacing ?? .off)
    }

    private var siteEditor: some View {
        let kind = ShomerCommand.classify(command, against: snap.config)
        return NavigationStack {
            Form {
                Section {
                    HStack(spacing: 12) {
                        SiteIconView(domain: limit.sites.first ?? "", url: store.iconURL(for: limit.sites.first ?? ""), size: 36)
                        VStack(alignment: .leading, spacing: 2) {
                            TextField("Name", text: $name).font(.headline)
                            Text(limit.sites.joined(separator: ", ")).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }

                Section {
                    Stepper(value: $minutes, in: 5...600, step: 5) {
                        HStack {
                            Text("Each day")
                            Spacer()
                            Text(ShomerFormat.hm(Double(minutes))).bold().monospacedDigit()
                        }
                    }
                    if !snap.isManagedOff("limit.days") {
                        HStack(spacing: 6) {
                            ForEach(Self.dayNames, id: \.0) { idx, lbl in
                                let on = days.contains(idx)
                                Button(lbl) {
                                    if on { if days.count > 1 { days.remove(idx) } } else { days.insert(idx) }
                                }
                                .font(.subheadline.weight(.semibold))
                                .frame(width: 34, height: 34)
                                .foregroundStyle(on ? Color.white : Color.primary)
                                .background(on ? ShomerColors.accent : Color.primary.opacity(0.08), in: Circle())
                                .buttonStyle(.plain)
                            }
                        }
                        .frame(maxWidth: .infinity)
                    }
                } header: {
                    Text("Time")
                } footer: {
                    if !snap.isManagedOff("limit.days") { Text("The limit counts on the highlighted days. On the others the sites are free.") }
                }

                if limit.sites.count > 1 {
                    Section {
                        ForEach(limit.sites, id: \.self) { d in
                            Picker(selection: Binding(
                                get: { sublimits[d] ?? 0 },
                                set: { v in if v == 0 { sublimits.removeValue(forKey: d) } else { sublimits[d] = min(minutes, v) } }
                            )) {
                                Text("No cap").tag(0)
                                ForEach([5, 10, 15, 20, 30, 45, 60, 90, 120].filter { $0 <= minutes }, id: \.self) { m in
                                    Text("Up to \(ShomerFormat.hm(Double(m)))").tag(m)
                                }
                            } label: {
                                HStack(spacing: 8) {
                                    SiteIconView(domain: d, url: store.iconURL(for: d), size: 20)
                                    Text(ShomerFormat.siteName(d))
                                }
                            }
                        }
                    } header: {
                        Text("Inside this limit")
                    } footer: {
                        Text("A cap keeps one site from using up the whole limit.")
                    }
                }

                Section {
                    Picker("Pacing", selection: Binding(
                        get: { presetKey(pacing) },
                        set: { k in
                            switch k {
                            case "gentle": pacing = .gentle
                            case "balanced": pacing = .balanced
                            case "strict": pacing = .strict
                            case "off": pacing = .off
                            default: break
                            }
                        }
                    )) {
                        Text("Off").tag("off")
                        Text("Gentle").tag("gentle")
                        Text("Balanced").tag("balanced")
                        Text("Strict").tag("strict")
                        if presetKey(pacing) == "custom" { Text("Custom").tag("custom") }
                    }
                    if pacing.enabled {
                        Stepper("Normal speed for \(pacing.graceMinutes)m", value: $pacing.graceMinutes, in: 5...60, step: 5)
                        Stepper("Up to \(String(format: "%.2g", pacing.maxMultiplier))× after that", value: $pacing.maxMultiplier, in: 1.25...4.0, step: 0.25)
                        Stepper("A \(pacing.cooldownMinutes)m break resets it", value: $pacing.cooldownMinutes, in: 5...30, step: 5)
                        Stepper(pacing.breakMinutes == 0 ? "No forced break" : "Forced \(pacing.breakMinutes)m break at the top", value: $pacing.breakMinutes, in: 0...20, step: 5)
                    }
                } header: {
                    Text("Pacing")
                } footer: {
                    Text(pacing.enabled
                         ? "In one long sitting, time counts faster: normal for the first \(pacing.graceMinutes) minutes, then up to \(String(format: "%.2g", pacing.maxMultiplier))× as fast. Taking a break resets it."
                         : "Time counts at normal speed however long you stay.")
                }

                if changed {
                    Section {
                        Label(kindText(kind), systemImage: kind == .loosen ? "lock.fill" : "checkmark.circle.fill")
                            .font(.footnote)
                            .foregroundStyle(kind == .loosen ? ShomerColors.warn : ShomerColors.ok)
                    }
                }

                if store.canLoosen() && !snap.isManagedOff("limit.remove") {
                    Section {
                        Button("Remove this limit", role: .destructive) { confirmRemove = true }
                    }
                }
            }
            .navigationTitle(limit.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let cmd = command
                        dismiss()
                        Task { await store.act(cmd, ok: "Saved") }
                    }
                    .disabled(!changed || (kind == .loosen && !store.canLoosen(limitId: limit.id)))
                }
            }
            .confirmationDialog("Remove the \(limit.name) limit?", isPresented: $confirmRemove, titleVisibility: .visible) {
                Button("Remove", role: .destructive) {
                    dismiss()
                    Task { await store.act(.limitRemove(id: limit.id), ok: "\(limit.name) removed") }
                }
            } message: {
                Text("Its sites will be free again.")
            }
        }
    }

    private func kindText(_ kind: ChangeKind) -> String {
        switch kind {
        case .loosen:
            return store.canLoosen(limitId: limit.id)
                ? "This loosens the limit, so it asks for the password."
                : "This loosens the limit. Do it on \(snap.config.deviceName), with the password."
        default:
            return "Applies right away."
        }
    }

    private func presetKey(_ p: PacingConfig) -> String {
        if !p.enabled { return "off" }
        if p == .gentle { return "gentle" }
        if p == .balanced { return "balanced" }
        if p == .strict { return "strict" }
        return "custom"
    }
}

// MARK: - Add a limit

private struct PhoneAddLimitSheet: View {
    @Environment(PhoneStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let snap: ShomerSnapshot
    @State private var domain = ""
    @State private var minutes = 30
    @State private var pacing = PacingConfig.off
    private static let popular = ["youtube.com", "instagram.com", "tiktok.com", "reddit.com", "x.com", "twitch.tv", "netflix.com"]

    private var taken: Set<String> { Set(snap.config.limits.flatMap(\.sites)) }

    var body: some View {
        let d = ShomerFormat.normalizeDomain(domain)
        NavigationStack {
            Form {
                Section {
                    TextField("Website, like hulu.com", text: $domain)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(Self.popular.filter { !taken.contains($0) }, id: \.self) { site in
                                Button {
                                    domain = site
                                } label: {
                                    HStack(spacing: 5) {
                                        SiteIconView(domain: site, url: store.iconURL(for: site), size: 16)
                                        Text(ShomerFormat.siteName(site))
                                    }
                                }
                                .buttonStyle(.bordered)
                                .tint(d == site ? ShomerColors.accent : .secondary)
                            }
                        }
                    }
                } header: {
                    Text("Site")
                } footer: {
                    if let d, taken.contains(d) { Text("\(d) already has a limit. Change it in the list.") }
                }

                Section("Each day") {
                    Picker("Each day", selection: $minutes) {
                        ForEach([15, 30, 45, 60, 90, 120], id: \.self) { m in
                            Text(ShomerFormat.hm(Double(m))).tag(m)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                Section {
                    Toggle("Pacing", isOn: Binding(get: { pacing.enabled }, set: { pacing = $0 ? .balanced : .off }))
                } footer: {
                    Text("With pacing, long sittings use up the time faster. You can tune it later.")
                }
            }
            .navigationTitle("Add a limit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        guard let d else { return }
                        dismiss()
                        Task {
                            await store.act(.limitAdd(name: nil, sites: [d], minutes: minutes, days: [0, 1, 2, 3, 4, 5, 6], pacing: pacing.enabled ? pacing : nil),
                                            ok: "\(ShomerFormat.siteName(d)): \(ShomerFormat.hm(Double(minutes))) a day")
                        }
                    }
                    .disabled(d == nil || taken.contains(d ?? ""))
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: - Block a site

private struct PhoneBlockSiteSheet: View {
    @Environment(PhoneStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let snap: ShomerSnapshot
    @State private var domain = ""
    @State private var scheduled = false
    @State private var days: Set<Int> = [1, 2, 3, 4, 5]
    @State private var from = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: .now) ?? .now
    @State private var to = Calendar.current.date(bySettingHour: 17, minute: 0, second: 0, of: .now) ?? .now
    private static let popular = ["reddit.com", "x.com", "tiktok.com", "youtube.com", "instagram.com", "netflix.com"]
    private static let dayNames = [(0, "S"), (1, "M"), (2, "T"), (3, "W"), (4, "T"), (5, "F"), (6, "S")]

    var body: some View {
        let d = ShomerFormat.normalizeDomain(domain)
        NavigationStack {
            Form {
                Section {
                    TextField("example.com", text: $domain)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(Self.popular, id: \.self) { site in
                                Button {
                                    domain = site
                                } label: {
                                    HStack(spacing: 5) {
                                        SiteIconView(domain: site, url: store.iconURL(for: site), size: 16)
                                        Text(ShomerFormat.siteName(site))
                                    }
                                }
                                .buttonStyle(.bordered)
                                .tint(d == site ? ShomerColors.accent : .secondary)
                            }
                        }
                    }
                } header: {
                    Text("Site")
                } footer: {
                    Text("It won’t open in any browser on \(snap.config.deviceName).")
                }

                Section {
                    Picker("When", selection: $scheduled) {
                        Text("Always").tag(false)
                        Text("On a schedule").tag(true)
                    }
                    .pickerStyle(.segmented)
                    if scheduled {
                        HStack(spacing: 6) {
                            ForEach(Self.dayNames, id: \.0) { idx, lbl in
                                let on = days.contains(idx)
                                Button(lbl) {
                                    if on { if days.count > 1 { days.remove(idx) } } else { days.insert(idx) }
                                }
                                .font(.subheadline.weight(.semibold))
                                .frame(width: 34, height: 34)
                                .foregroundStyle(on ? Color.white : Color.primary)
                                .background(on ? ShomerColors.accent : Color.primary.opacity(0.08), in: Circle())
                                .buttonStyle(.plain)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        DatePicker("From", selection: $from, displayedComponents: .hourAndMinute)
                        DatePicker("To", selection: $to, displayedComponents: .hourAndMinute)
                    }
                } header: {
                    Text("When")
                } footer: {
                    if scheduled { Text("Blocked \(ShomerFormat.daysText(days.sorted())) from \(hhmm(from)) to \(hhmm(to)), open the rest of the time.") }
                }
            }
            .navigationTitle("Block a site")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Block") {
                        let low = domain.lowercased()
                        if low.contains("youtube.com/shorts") || low.contains("youtube.com/source") {
                            store.showToast("YouTube Shorts are already sent back to youtube.com.")
                            return
                        }
                        guard let d else { return }
                        let window = scheduled ? TimeWindow(days: days.sorted(), from: hhmm(from), to: hhmm(to)) : nil
                        dismiss()
                        Task { await store.act(.blockAdd(domain: d, window: window), ok: "\(ShomerFormat.siteName(d)) blocked") }
                    }
                    .disabled(d == nil)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func hhmm(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }
}

// MARK: - Quiet hours (computers Shomer runs on by itself)

private struct PhoneQuietSheet: View {
    @Environment(PhoneStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let quiet: QuietConfig
    @State private var on: Bool
    @State private var from: Date
    @State private var to: Date

    init(quiet: QuietConfig) {
        self.quiet = quiet
        _on = State(initialValue: quiet.on)
        _from = State(initialValue: Self.date(quiet.from))
        _to = State(initialValue: Self.date(quiet.to))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Quiet hours", isOn: $on)
                    if on {
                        DatePicker("From", selection: $from, displayedComponents: .hourAndMinute)
                        DatePicker("To", selection: $to, displayedComponents: .hourAndMinute)
                    }
                } footer: {
                    Text("Every limited site is blocked during quiet hours, whatever time is left.")
                }
            }
            .navigationTitle("Quiet hours")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let cmd = ShomerCommand.quietSet(on: on, from: Self.hhmm(from), to: Self.hhmm(to))
                        dismiss()
                        Task { await store.act(cmd, ok: on ? "Quiet hours \(Self.hhmm(from)) to \(Self.hhmm(to))" : "Quiet hours off") }
                    }
                }
            }
        }
        .presentationDetents([.medium])
    }

    private static func date(_ hm: String) -> Date {
        let p = hm.split(separator: ":").compactMap { Int($0) }
        return Calendar.current.date(bySettingHour: p.first ?? 23, minute: p.count > 1 ? p[1] : 0, second: 0, of: .now) ?? .now
    }

    private static func hhmm(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: d)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }
}
