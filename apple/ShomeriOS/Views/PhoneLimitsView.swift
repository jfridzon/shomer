import SwiftUI

struct PhoneLimitsView: View {
    @Environment(PhoneStore.self) private var store
    let snap: ShomerSnapshot

    @State private var showAdd = false
    @State private var showBlock = false
    @State private var editing: LimitConfig?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    PhonePageHeader(title: "Limits", isOpen: snap.state.focus == nil)

                    Text("Daily limits on \(snap.config.deviceName)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)

                    VStack(spacing: 0) {
                        if snap.config.limits.isEmpty {
                            Text("None yet.")
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(16)
                        } else {
                            ForEach(Array(snap.config.limits.enumerated()), id: \.element.id) { idx, lim in
                                if idx > 0 { Divider() }
                                Button {
                                    editing = lim
                                } label: {
                                    HStack(spacing: 12) {
                                        SiteIconView(domain: lim.sites.first ?? "", url: store.iconURL(for: lim.sites.first ?? ""))
                                        VStack(alignment: .leading, spacing: 2) {
                                            HStack(spacing: 6) {
                                                Text(lim.name).font(.headline).foregroundStyle(.primary)
                                                if lim.isTrial { TrialBadge() }
                                            }
                                            let sub = (lim.sublimits ?? [:]).map { "\(ShomerFormat.siteName($0.key)) ≤ \($0.value)m" }.joined(separator: " · ")
                                            let pace = lim.pacing?.enabled == true ? "Pace \(String(format: "%.1f×", lim.pacing?.maxMultiplier ?? 2.5))" : ""
                                            let meta = [lim.isApp ? "Mac app + \(lim.sites.joined(separator: ", "))" : lim.sites.joined(separator: ", "), sub, pace].filter { !$0.isEmpty }.joined(separator: " · ")
                                            Text(meta).font(.caption).foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        Text(ShomerFormat.hm(Double(lim.minutes)))
                                            .font(.headline).monospacedDigit()
                                            .foregroundStyle(.primary)
                                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                                    }
                                    .padding(14)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                    if let note = snap.managed?.phoneNote {
                        Text(note)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 4)
                    }

                    VStack(spacing: 0) {
                        Button { showAdd = true } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "plus.circle").foregroundStyle(ShomerColors.accent)
                                Text("Add a limit").font(.body.weight(.medium))
                                Spacer()
                            }
                            .padding(14)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        Divider()

                        Button { showBlock = true } label: {
                            HStack(spacing: 10) {
                                Image(systemName: "nosign").foregroundStyle(ShomerColors.accent)
                                Text("Block a site").font(.body.weight(.medium))
                                Spacer()
                            }
                            .padding(14)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 16)
            }
            .shomerPhonePage()
            .refreshable { await store.refresh() }
            .sheet(isPresented: $showAdd) { PhoneAddLimitSheet() }
            .sheet(isPresented: $showBlock) { PhoneBlockSiteSheet(deviceName: snap.config.deviceName) }
            .sheet(item: $editing) { lim in
                if lim.isApp {
                    AppLimitEditor(limit: lim, status: snap.state.limits.first { $0.id == lim.id }) { cmd, ok in await store.act(cmd, ok: ok) }
                        .presentationDetents([.medium, .large])
                } else {
                    PhoneEditLimitSheet(snap: snap, limit: lim)
                }
            }
        }
    }
}

private struct PhoneEditLimitSheet: View {
    @Environment(PhoneStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let snap: ShomerSnapshot
    let limit: LimitConfig

    @State private var minutes: Double
    @State private var days: Set<Int>
    @State private var sublimits: [String: Int]
    @State private var pacing: PacingConfig

    private static let dayNames = [(0, "S"), (1, "M"), (2, "T"), (3, "W"), (4, "T"), (5, "F"), (6, "S")]

    init(snap: ShomerSnapshot, limit: LimitConfig) {
        self.snap = snap
        self.limit = limit
        _minutes = State(initialValue: Double(limit.minutes))
        _days = State(initialValue: Set(limit.days))
        _sublimits = State(initialValue: limit.sublimits ?? [:])
        _pacing = State(initialValue: limit.pacing ?? .off)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Daily budget") {
                    HStack {
                        Text("Time per day")
                        Spacer()
                        Text(ShomerFormat.hm(minutes)).bold().monospacedDigit()
                    }
                    Slider(value: $minutes, in: 5...240, step: 5)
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
                    .frame(maxWidth: .infinity)
                }

                if limit.sites.count > 1 {
                    Section("Sub-limits inside this group") {
                        ForEach(limit.sites, id: \.self) { d in
                            Picker(ShomerFormat.siteName(d), selection: Binding(
                                get: { sublimits[d] ?? 0 },
                                set: { v in
                                    if v == 0 { sublimits.removeValue(forKey: d) }
                                    else { sublimits[d] = min(Int(minutes), v) }
                                }
                            )) {
                                Text("No cap").tag(0)
                                ForEach([5, 10, 15, 20, 30, 45, 60, 90].filter { $0 <= Int(minutes) }, id: \.self) { m in
                                    Text("Max \(ShomerFormat.hm(Double(m)))").tag(m)
                                }
                            }
                        }
                    }
                }

                Section {
                    Picker("Preset", selection: Binding(
                        get: { presetKey(pacing) },
                        set: { k in
                            switch k {
                            case "off": pacing = .off
                            case "gentle": pacing = .gentle
                            case "balanced": pacing = .balanced
                            case "strict": pacing = .strict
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
                        Stepper("Green zone: \(pacing.graceMinutes)m", value: $pacing.graceMinutes, in: 5...60, step: 5)
                        Stepper("Max pace: \(String(format: "%.2gx", pacing.maxMultiplier))", value: $pacing.maxMultiplier, in: 1.25...4.0, step: 0.25)
                        Stepper("Break to reset: \(pacing.cooldownMinutes)m", value: $pacing.cooldownMinutes, in: 5...30, step: 5)
                        Stepper("Forced pause at max: \(pacing.breakMinutes == 0 ? "Off" : "\(pacing.breakMinutes)m")", value: $pacing.breakMinutes, in: 0...20, step: 5)
                    }
                } header: {
                    Text("Continuous session pace")
                } footer: {
                    Text("Tightening applies right away. Loosening happens on the computer.")
                }
            }
            .navigationTitle(limit.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let mins = Int(minutes)
                        var cleanSub: [String: Int] = [:]
                        for d in limit.sites { if let v = sublimits[d], v > 0 { cleanSub[d] = min(mins, v) } }
                        dismiss()
                        Task {
                            await store.act(.limitUpdate(id: limit.id, minutes: mins, days: days.sorted(), sublimits: cleanSub, pacing: pacing))
                        }
                    }
                }
            }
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

private struct PhoneAddLimitSheet: View {
    @Environment(PhoneStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var domain = ""
    @State private var minutes = 30
    private static let popular = ["youtube.com", "instagram.com", "tiktok.com", "reddit.com", "x.com", "twitch.tv"]

    var body: some View {
        NavigationStack {
            Form {
                Section("Site") {
                    TextField("Website, like hulu.com", text: $domain)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(Self.popular, id: \.self) { site in
                                Button(ShomerFormat.siteName(site)) { domain = site }
                                    .buttonStyle(.bordered)
                                    .tint(ShomerFormat.normalizeDomain(domain) == site ? ShomerColors.accent : .secondary)
                            }
                        }
                    }
                }
                Section("Daily limit") {
                    Picker("Daily limit", selection: $minutes) {
                        ForEach([15, 30, 45, 60, 90, 120], id: \.self) { m in
                            Text(ShomerFormat.hm(Double(m))).tag(m)
                        }
                    }
                    .pickerStyle(.segmented)
                }
            }
            .navigationTitle("Add a limit")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        guard let d = ShomerFormat.normalizeDomain(domain) else { return }
                        dismiss()
                        Task { await store.act(.limitAdd(name: nil, sites: [d], minutes: minutes, days: [0, 1, 2, 3, 4, 5, 6])) }
                    }
                    .disabled(ShomerFormat.normalizeDomain(domain) == nil)
                }
            }
        }
    }
}

private struct PhoneBlockSiteSheet: View {
    @Environment(PhoneStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let deviceName: String
    @State private var domain = ""
    private static let popular = ["reddit.com", "x.com", "tiktok.com", "youtube.com", "instagram.com", "netflix.com"]

    var body: some View {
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
                                Button(ShomerFormat.siteName(site)) { domain = site }
                                    .buttonStyle(.bordered)
                                    .tint(ShomerFormat.normalizeDomain(domain) == site ? ShomerColors.accent : .secondary)
                            }
                        }
                    }
                } footer: {
                    Text("It won’t open in any browser on \(deviceName).")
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
                            store.showToast("YouTube Shorts are redirected to youtube.com automatically.")
                            return
                        }
                        guard let d = ShomerFormat.normalizeDomain(domain) else { return }
                        dismiss()
                        Task { await store.act(.blockAdd(domain: d), ok: "\(d) blocked") }
                    }
                    .disabled(ShomerFormat.normalizeDomain(domain) == nil)
                }
            }
        }
    }
}
