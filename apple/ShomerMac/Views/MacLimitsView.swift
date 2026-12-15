import SwiftUI

public struct MacLimitsView: View {
    @Environment(MacStore.self) private var store
    public let snap: ShomerSnapshot
    public var availableWidth: CGFloat = 700
    @State private var showAdd = false
    @State private var editing: LimitConfig?

    public init(snap: ShomerSnapshot, availableWidth: CGFloat = 700) {
        self.snap = snap
        self.availableWidth = availableWidth
    }

    public var body: some View {
        let narrow = availableWidth < 460
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: narrow ? .center : .bottom) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(snap.config.limits.count) limits").font(narrow ? .caption : .subheadline).foregroundStyle(.secondary)
                        Text("Limits").font(narrow ? .title2.bold() : .largeTitle.bold())
                    }
                    Spacer()
                    Button(narrow ? "+ Limit" : "+ New limit") { showAdd = true }
                        .buttonStyle(.borderedProminent)
                        .controlSize(narrow ? .regular : .large)
                }

                VStack(spacing: 0) {
                    if snap.config.limits.isEmpty {
                        Text("None yet. Sites with a limit can be used for a set time each day.")
                            .foregroundStyle(.secondary)
                            .padding(18)
                    } else {
                        ForEach(Array(snap.config.limits.enumerated()), id: \.element.id) { idx, l in
                            if idx > 0 { Divider() }
                            Button {
                                editing = l
                            } label: {
                                HStack(spacing: 12) {
                                    SiteIconView(domain: l.sites.first ?? "", url: store.iconURL(for: l.sites.first ?? ""))
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 6) {
                                            Text(l.name).font(.headline)
                                            if l.isTrial { TrialBadge() }
                                        }
                                        let subSummary = (l.sublimits ?? [:]).map { "\(ShomerFormat.siteName($0.key)) ≤ \($0.value)m" }.joined(separator: " · ")
                                        let paceSummary = l.pacing?.enabled == true ? "Pace \(String(format: "%.1f×", l.pacing?.maxMultiplier ?? 2.5))" : ""
                                        let meta = [l.isApp ? "Mac app + \(l.sites.joined(separator: ", "))" : l.sites.joined(separator: ", "), subSummary, paceSummary].filter { !$0.isEmpty }.joined(separator: " · ")
                                        Text(meta).font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Text(ShomerFormat.hm(Double(l.minutes)))
                                        .font(.headline).monospacedDigit()
                                    Image(systemName: "chevron.right").foregroundStyle(.secondary)
                                }
                                .padding(14)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .shomerGlass(cornerRadius: 18)

                if let mq = snap.managed?.quiet {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Quiet hours").font(.caption).foregroundStyle(.secondary)
                        HStack(spacing: 12) {
                            Image(systemName: "moon.fill").foregroundStyle(ShomerColors.accent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(mq.title).font(.headline)
                                Text(mq.text).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                        .padding(14)
                        .shomerGlass(cornerRadius: 16)
                    }
                } else {
                    MacQuietCard(quiet: snap.config.quiet)
                }
            }
            .shomerGlassContainer(spacing: 14)
            .padding(.horizontal, narrow ? 14 : 22)
            .padding(.top, narrow ? 10 : 14)
            .padding(.bottom, 22)
        }
        .sheet(isPresented: $showAdd) { MacLimitEditorSheet(snap: snap, existing: nil) }
        .sheet(item: $editing) { lim in
            if lim.isApp {
                AppLimitEditor(limit: lim, status: snap.state.limits.first { $0.id == lim.id }) { cmd, ok in await store.act(cmd, ok: ok) }
                    .frame(width: 460, height: 520)
            } else {
                MacLimitEditorSheet(snap: snap, existing: lim)
            }
        }
    }
}

struct MacLimitEditorSheet: View {
    @Environment(MacStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    let snap: ShomerSnapshot
    let existing: LimitConfig?

    @State private var name: String
    @State private var siteInput = ""
    @State private var sites: [String]
    @State private var minutes: Double
    @State private var days: Set<Int>
    @State private var sublimits: [String: Int]
    @State private var pacing: PacingConfig

    private static let popular = ["youtube.com", "instagram.com", "tiktok.com", "reddit.com", "x.com", "twitch.tv"]
    private static let dayNames = [(0, "S"), (1, "M"), (2, "T"), (3, "W"), (4, "T"), (5, "F"), (6, "S")]

    init(snap: ShomerSnapshot, existing: LimitConfig?) {
        self.snap = snap
        self.existing = existing
        _name = State(initialValue: existing?.name ?? "")
        _sites = State(initialValue: existing?.sites ?? [])
        _minutes = State(initialValue: Double(existing?.minutes ?? 30))
        _days = State(initialValue: Set(existing?.days ?? [0, 1, 2, 3, 4, 5, 6]))
        _sublimits = State(initialValue: existing?.sublimits ?? [:])
        _pacing = State(initialValue: existing?.pacing ?? .off)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text(existing == nil ? "New limit" : "Edit limit").font(.title2.bold())

                VStack(alignment: .leading, spacing: 6) {
                    Text("Name (optional)").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    TextField("Social media, Video...", text: $name)
                        .textFieldStyle(.roundedBorder)
                }

                if existing != nil && snap.isManagedOff("limit.sites") {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Sites").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        HStack {
                            ForEach(sites, id: \.self) { d in
                                Text(d).font(.caption).padding(.horizontal, 10).padding(.vertical, 5)
                                    .background(Color.primary.opacity(0.08), in: Capsule())
                            }
                        }
                    }
                } else {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Sites").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        HStack {
                            TextField("youtube.com", text: $siteInput)
                                .textFieldStyle(.roundedBorder)
                                .onSubmit { addTypedSite() }
                            Button("Add") { addTypedSite() }
                        }
                        if !sites.isEmpty {
                            HStack {
                                ForEach(sites, id: \.self) { d in
                                    HStack(spacing: 4) {
                                        Text(d).font(.caption)
                                        Button("×") {
                                            sites.removeAll { $0 == d }
                                            sublimits.removeValue(forKey: d)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                    .padding(.horizontal, 9).padding(.vertical, 4)
                                    .background(ShomerColors.accent.opacity(0.14), in: Capsule())
                                }
                            }
                        }
                        let quick = Self.popular.filter { !sites.contains($0) }
                        if !quick.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    ForEach(quick, id: \.self) { s in
                                        Button("+ \(ShomerFormat.siteName(s))") { sites.append(s) }
                                            .buttonStyle(.bordered)
                                            .controlSize(.small)
                                    }
                                }
                            }
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Time per day").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        Spacer()
                        Text(ShomerFormat.hm(minutes)).font(.headline).monospacedDigit()
                    }
                    Slider(value: $minutes, in: 5...240, step: 5)
                    HStack {
                        ForEach([15, 30, 45, 60, 90, 120], id: \.self) { m in
                            Button(ShomerFormat.hm(Double(m))) { minutes = Double(m) }
                                .buttonStyle(.bordered)
                                .tint(Int(minutes) == m ? ShomerColors.accent : .secondary)
                        }
                    }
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

                if sites.count > 1 {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Sub-limits inside this group").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        Text("Cap an individual site inside the shared \(ShomerFormat.hm(minutes)) pool.")
                            .font(.caption).foregroundStyle(.secondary)
                        ForEach(sites, id: \.self) { d in
                            HStack {
                                Text(ShomerFormat.siteName(d))
                                Spacer()
                                Picker("", selection: Binding(
                                    get: { sublimits[d] ?? 0 },
                                    set: { val in
                                        if val == 0 { sublimits.removeValue(forKey: d) }
                                        else { sublimits[d] = min(Int(minutes), val) }
                                    }
                                )) {
                                    Text("No cap").tag(0)
                                    ForEach([5, 10, 15, 20, 30, 45, 60, 90].filter { $0 <= Int(minutes) }, id: \.self) { m in
                                        Text("Max \(ShomerFormat.hm(Double(m)))").tag(m)
                                    }
                                }
                                .frame(width: 140)
                            }
                        }
                    }
                    .padding(12)
                    .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12))
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Continuous session pace").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Text("Burn budget faster during long unbroken sessions so short breaks keep you green.")
                        .font(.caption).foregroundStyle(.secondary)
                    HStack {
                        presetBtn("Off", preset: .off)
                        presetBtn("Gentle", preset: .gentle)
                        presetBtn("Balanced", preset: .balanced)
                        presetBtn("Strict", preset: .strict)
                    }
                    if pacing.enabled {
                        VStack(alignment: .leading, spacing: 8) {
                            Stepper("Green 1.0× zone: \(pacing.graceMinutes)m", value: $pacing.graceMinutes, in: 5...60, step: 5)
                            Stepper("Ramp window: \(pacing.rampMinutes)m", value: $pacing.rampMinutes, in: 5...60, step: 5)
                            HStack {
                                Text("Max burn rate: \(String(format: "%.2gx", pacing.maxMultiplier))")
                                Slider(value: $pacing.maxMultiplier, in: 1.25...4.0, step: 0.25)
                            }
                            Stepper("Break to reset: \(pacing.cooldownMinutes)m", value: $pacing.cooldownMinutes, in: 5...30, step: 5)
                            Stepper("Forced pause at max: \(pacing.breakMinutes == 0 ? "Off" : "\(pacing.breakMinutes)m")", value: $pacing.breakMinutes, in: 0...20, step: 5)
                        }
                        .font(.caption)
                        .padding(.top, 4)
                    }
                }
                .padding(12)
                .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12))

                if existing != nil, let note = snap.managed?.limitNote {
                    Text(note).font(.caption).foregroundStyle(.secondary)
                }

                HStack {
                    if let existing, !snap.isManagedOff("limit.remove") || snap.managed != nil {
                        Button("Delete", role: .destructive) {
                            dismiss()
                            Task { await store.act(.limitRemove(id: existing.id)) }
                        }
                    }
                    Spacer()
                    Button("Cancel") { dismiss() }
                    Button("Save") { save() }
                        .buttonStyle(.borderedProminent)
                        .disabled(sites.isEmpty)
                }
            }
            .padding(24)
        }
        .frame(width: 500, height: 560)
    }

    private func presetBtn(_ title: String, preset: PacingConfig) -> some View {
        let active = (pacing.enabled == preset.enabled) && (!preset.enabled || (pacing.graceMinutes == preset.graceMinutes && pacing.maxMultiplier == preset.maxMultiplier && pacing.breakMinutes == preset.breakMinutes))
        return Button(title) { pacing = preset }
            .buttonStyle(.bordered)
            .tint(active ? ShomerColors.accent : .secondary)
    }

    private func addTypedSite() {
        if let d = ShomerFormat.normalizeDomain(siteInput), !sites.contains(d) {
            sites.append(d)
            siteInput = ""
        }
    }

    private func save() {
        addTypedSite()
        let mins = Int(minutes)
        var cleanSub: [String: Int] = [:]
        for d in sites {
            if let v = sublimits[d], v > 0 { cleanSub[d] = min(mins, v) }
        }
        dismiss()
        if let existing {
            Task {
                await store.act(.limitUpdate(
                    id: existing.id,
                    name: name.isEmpty ? nil : name,
                    sites: snap.isManagedOff("limit.sites") ? nil : sites,
                    minutes: mins,
                    days: days.sorted(),
                    sublimits: cleanSub,
                    pacing: pacing
                ))
            }
        } else {
            Task {
                await store.act(.limitAdd(
                    name: name.isEmpty ? nil : name,
                    sites: sites,
                    minutes: mins,
                    days: days.sorted(),
                    sublimits: cleanSub,
                    pacing: pacing
                ))
            }
        }
    }
}

private struct MacQuietCard: View {
    @Environment(MacStore.self) private var store
    let quiet: QuietConfig
    @State private var editing = false
    @State private var fromTime = Date()
    @State private var toTime = Date()

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Quiet hours").font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 12) {
                Image(systemName: "moon.fill").foregroundStyle(ShomerColors.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Block limited sites overnight").font(.headline)
                    Text("\(quiet.from) to \(quiet.to)").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Hours") {
                    fromTime = parseHM(quiet.from)
                    toTime = parseHM(quiet.to)
                    editing = true
                }
                .buttonStyle(.bordered)
                Toggle("", isOn: Binding(
                    get: { quiet.on },
                    set: { v in Task { await store.act(.quietSet(on: v), ok: v ? "Quiet hours on" : "Quiet hours off") } }
                ))
                .labelsHidden()
            }
            .padding(14)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .sheet(isPresented: $editing) {
            VStack(alignment: .leading, spacing: 14) {
                Text("Quiet hours").font(.title2.bold())
                HStack(spacing: 14) {
                    DatePicker("From", selection: $fromTime, displayedComponents: .hourAndMinute)
                    DatePicker("To", selection: $toTime, displayedComponents: .hourAndMinute)
                }
                HStack {
                    Spacer()
                    Button("Cancel") { editing = false }
                    Button("Save") {
                        editing = false
                        Task { await store.act(.quietSet(on: true, from: formatHM(fromTime), to: formatHM(toTime)), ok: "Quiet hours saved") }
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding(24)
            .frame(width: 360)
        }
    }

    private func parseHM(_ hm: String) -> Date {
        let p = hm.split(separator: ":").compactMap { Int($0) }
        var c = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        c.hour = p.first ?? 23
        c.minute = p.dropFirst().first ?? 0
        return Calendar.current.date(from: c) ?? Date()
    }

    private func formatHM(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", c.hour ?? 23, c.minute ?? 0)
    }
}
