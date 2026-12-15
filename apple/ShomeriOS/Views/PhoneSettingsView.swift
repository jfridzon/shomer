import SwiftUI

struct PhoneSettingsView: View {
    @Environment(PhoneStore.self) private var store
    let snap: ShomerSnapshot
    @State private var confirmUnpair = false

    private static let goals = [0, 60, 90, 120, 150, 180, 240]

    var body: some View {
        @Bindable var store = store
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 14) {
                        InteractiveShomerMark(style: store.prefs.animStyle, sound: store.prefs.soundStyle, size: 52, startOpen: false)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(snap.managed?.title ?? commitmentTitle).font(.headline)
                            Text(snap.managed?.detail ?? commitmentDetail).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section {
                    Picker("Daily goal", selection: Binding(
                        get: { store.prefs.goalMinutes ?? 0 },
                        set: { store.prefs.goalMinutes = $0 == 0 ? nil : $0 }
                    )) {
                        ForEach(Self.goals, id: \.self) { m in
                            Text(m == 0 ? "None" : ShomerFormat.hm(Double(m))).tag(m)
                        }
                    }
                    Toggle(isOn: Binding(
                        get: { store.prefs.liveTimerEnabled },
                        set: { on in
                            store.prefs.liveTimerEnabled = on
                            if let snap = store.snapshot { Task { await ShomerLiveActivity.syncSession(with: snap) } }
                        }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Live timer on the Lock Screen")
                            Text("While you are on a limited site on \(snap.config.deviceName).").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("Your time")
                } footer: {
                    Text("The goal is yours, below what the limits allow: Today and Insights show how close you are. It never blocks anything.")
                }

                Section {
                    LabeledContent("Connected", value: store.connectionText)
                    LabeledContent("Day starts at", value: ShomerFormat.timeOf(Double(dayStartMs)))
                    if !snap.isManagedOff("private") && snap.managed == nil {
                        Toggle("Block private windows", isOn: Binding(
                            get: { snap.config.privateWindows },
                            set: { v in Task { await store.act(.privateSet(on: v), ok: v ? "Private windows blocked" : "Private windows allowed") } }
                        ))
                    }
                    NavigationLink {
                        PhoneActivityView(snap: snap)
                    } label: {
                        Label("Recent activity", systemImage: "clock.arrow.circlepath")
                    }
                } header: {
                    Text(snap.config.deviceName)
                } footer: {
                    Text(snap.managed?.settingsNote ?? "Changes from this phone apply on \(snap.config.deviceName) at once, or ask for the password when they loosen a rule.")
                }

                Section("This iPhone") {
                    TextField("Phone name", text: $store.prefs.phoneName)
                    Picker("Lock animation", selection: $store.prefs.animStyle) {
                        ForEach(LockAnimStyle.allCases) { Text($0.title).tag($0) }
                    }
                    HStack {
                        Picker("Lock sound", selection: $store.prefs.soundStyle) {
                            ForEach(LockSoundPreset.allCases) { Text($0.title).tag($0) }
                        }
                        Button {
                            ShomerSoundPlayer.shared.play(store.prefs.soundStyle, unlock: false)
                        } label: {
                            Image(systemName: "speaker.wave.2.fill")
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Play the lock sound")
                    }
                }

                Section {
                    Button("Unpair this iPhone", role: .destructive) { confirmUnpair = true }
                } footer: {
                    Text("Shomer \(snap.version)")
                        .frame(maxWidth: .infinity)
                        .padding(.top, 8)
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .shomerPage("Settings")
            .alert("Unpair from \(snap.config.deviceName)?", isPresented: $confirmUnpair) {
                Button("Unpair", role: .destructive) { store.unpair() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("To pair again, scan the code on \(snap.config.deviceName).")
            }
        }
    }

    private var dayStartMs: Double {
        Calendar.current.date(bySettingHour: snap.config.resetHour, minute: 0, second: 0, of: .now).map { $0.timeIntervalSince1970 * 1000 } ?? 0
    }

    private var commitmentTitle: String {
        switch snap.config.commitment.level {
        case "off": return "No commitment"
        case "firm": return "Firm commitment"
        case "locked": return "Locked commitment"
        default: return "\(snap.config.commitment.level.capitalized) commitment"
        }
    }

    private var commitmentDetail: String {
        switch snap.config.commitment.level {
        case "off": return "Every change applies right away, from the Mac or this phone."
        case "firm": return "Tightening applies at once. Loosening asks for your password and waits 15 minutes."
        case "locked": return "Tightening applies at once. Loosening needs your guardian’s password and waits a day."
        default: return "Changes sync with your computer."
        }
    }
}

/// What happened lately on the Mac: blocked visits, limits reached, changes and where they came from.
struct PhoneActivityView: View {
    @Environment(PhoneStore.self) private var store
    let snap: ShomerSnapshot

    var body: some View {
        List {
            if snap.events.isEmpty {
                Text("Nothing yet.").foregroundStyle(.secondary)
            }
            ForEach(Array(snap.events.prefix(60).enumerated()), id: \.offset) { _, e in
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: icon(e.kind))
                        .foregroundStyle(color(e.kind))
                        .frame(width: 24)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(e.text).font(.subheadline)
                        Text([day(e.t), e.from].compactMap { $0 }.joined(separator: " · "))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    if let h = e.host {
                        SiteIconView(domain: h, url: store.iconURL(for: h), size: 20)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(ShomerAmbientBackdrop())
        .navigationTitle("Recent activity")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func icon(_ kind: String) -> String {
        switch kind {
        case "blocked": return "nosign"
        case "limit": return "timer"
        case "cooldown": return "pause.circle"
        case "focus": return "scope"
        case "remote": return "iphone"
        case "pending": return "clock"
        default: return "slider.horizontal.3"
        }
    }

    private func color(_ kind: String) -> Color {
        switch kind {
        case "blocked", "limit": return ShomerColors.warn
        case "focus", "remote": return ShomerColors.accent
        default: return .secondary
        }
    }

    private func day(_ t: Double) -> String {
        let d = Date(timeIntervalSince1970: t / 1000)
        return Calendar.current.isDateInToday(d) ? d.formatted(date: .omitted, time: .shortened) : d.formatted(.dateTime.weekday(.abbreviated).hour().minute())
    }
}
