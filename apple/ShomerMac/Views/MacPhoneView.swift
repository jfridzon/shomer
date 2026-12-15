import AppKit
import CoreImage.CIFilterBuiltins
import SwiftUI
import UniformTypeIdentifiers

public struct MacPhoneView: View {
    @Environment(MacStore.self) private var store
    public let snap: ShomerSnapshot
    public var availableWidth: CGFloat = 700

    @State private var showGitHubSheet = false
    @State private var showQR = false

    public init(snap: ShomerSnapshot, availableWidth: CGFloat = 700) {
        self.snap = snap
        self.availableWidth = availableWidth
    }

    public var body: some View {
        let narrow = availableWidth < 460
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Your phone changes the same rules").font(narrow ? .caption : .subheadline).foregroundStyle(.secondary)
                    Text("Phone").font(narrow ? .title2.bold() : .largeTitle.bold())
                }

                VStack(spacing: 0) {
                    HStack(spacing: 12) {
                        Image(systemName: "wifi").foregroundStyle(ShomerColors.accent)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Same Wi-Fi").font(.headline)
                            Text("Your iPhone talks to this Mac directly. Every request is signed.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Toggle("", isOn: Binding(
                            get: { snap.config.sync.lan },
                            set: { v in Task { await store.act(.syncSet(lan: v)) } }
                        ))
                        .labelsHidden()
                    }
                    .padding(14)

                    Divider()

                    HStack(spacing: 12) {
                        Image(systemName: "cloud.fill").foregroundStyle(ShomerColors.accent)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Anywhere, through GitHub").font(.headline)
                            Text(snap.config.sync.github.map { "Encrypted notes in \($0.repo)" } ?? "Uses a private GitHub repository. Only encrypted notes leave your devices.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if snap.config.sync.github != nil {
                            Button("Disconnect") { Task { await store.act(.syncSet(clearGithub: true)) } }
                                .buttonStyle(.bordered)
                        } else {
                            Button("Set up") { showGitHubSheet = true }
                                .buttonStyle(.bordered)
                        }
                    }
                    .padding(14)
                }
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Pair Shomer iOS").font(.headline)
                        Text(snap.config.sync.lan || snap.config.sync.github != nil ? "Scan this code inside the Shomer iPhone app." : "Turn on Same Wi-Fi or GitHub first.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Show pairing code") {
                        Task {
                            await store.generatePairingCode()
                            if store.pairingResponse != nil { showQR = true }
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(!snap.config.sync.lan && snap.config.sync.github == nil)
                }
                .padding(18)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                if !snap.config.phones.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Paired phones").font(.caption).foregroundStyle(.secondary)
                        VStack(spacing: 0) {
                            ForEach(Array(snap.config.phones.enumerated()), id: \.element.id) { idx, ph in
                                if idx > 0 { Divider() }
                                HStack {
                                    Image(systemName: "iphone")
                                    VStack(alignment: .leading) {
                                        Text(ph.name).font(.headline)
                                        Text("Last seen \(ShomerFormat.timeOf(ph.lastSeen))").font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Button("Remove") {
                                        Task { await store.act(.phoneRemove(id: ph.id), ok: "Phone removed") }
                                    }
                                    .buttonStyle(.bordered)
                                }
                                .padding(14)
                            }
                        }
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                }
            }
            .padding(.horizontal, narrow ? 14 : 22)
            .padding(.top, narrow ? 10 : 14)
            .padding(.bottom, 22)
        }
        .sheet(isPresented: $showGitHubSheet) { MacGitHubSetupSheet() }
        .sheet(isPresented: $showQR) {
            if let pair = store.pairingResponse {
                MacQRPairSheet(pair: pair)
            }
        }
    }
}

struct MacQRPairSheet: View {
    @Environment(\.dismiss) private var dismiss
    let pair: PairingLinkResponse
    @State private var copied = false

    var body: some View {
        VStack(spacing: 16) {
            Text("Pair iPhone").font(.title2.bold())
            if let img = makeQR(pair.link) {
                Image(nsImage: img)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 210, height: 210)
                    .padding(12)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 16))
            }
            Text("Scan with the Shomer iPhone app (or paste the link below).")
                .font(.caption).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            HStack {
                Button(copied ? "Copied" : "Copy link") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(pair.link, forType: .string)
                    copied = true
                }
                .buttonStyle(.bordered)
                Button("Done") { dismiss() }
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(24)
        .frame(width: 360)
    }

    private func makeQR(_ text: String) -> NSImage? {
        let context = CIContext()
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        guard let cg = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: scaled.extent.width, height: scaled.extent.height))
    }
}

struct MacGitHubSetupSheet: View {
    @Environment(MacStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var repo = ""
    @State private var token = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Connect through GitHub").font(.title2.bold())
            Text("Uses a private repository you own with a fine-grained token (Contents: Read & write).")
                .font(.caption).foregroundStyle(.secondary)
            TextField("your-name/shomer-sync", text: $repo).textFieldStyle(.roundedBorder)
            SecureField("github_pat_...", text: $token).textFieldStyle(.roundedBorder)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Connect") {
                    let r = repo.trimmingCharacters(in: .whitespacesAndNewlines)
                    let t = token.trimmingCharacters(in: .whitespacesAndNewlines)
                    dismiss()
                    Task { await store.act(.syncSet(githubRepo: r, githubToken: t), ok: "Connected to GitHub") }
                }
                .buttonStyle(.borderedProminent)
                .disabled(repo.isEmpty || token.isEmpty)
            }
        }
        .padding(24)
        .frame(width: 400)
    }
}

public struct MacSettingsView: View {
    @Environment(MacStore.self) private var store
    public let snap: ShomerSnapshot
    public var availableWidth: CGFloat = 700
    @State private var deviceName: String
    @State private var showCommitmentSheet = false
    @AppStorage("ShomerMenuBarTimer") private var menuBarTimer = true

    public init(snap: ShomerSnapshot, availableWidth: CGFloat = 700) {
        self.snap = snap
        self.availableWidth = availableWidth
        _deviceName = State(initialValue: snap.config.deviceName)
    }

    public var body: some View {
        @Bindable var store = store
        let narrow = availableWidth < 460
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Shomer \(snap.version)").font(narrow ? .caption : .subheadline).foregroundStyle(.secondary)
                    Text("Settings").font(narrow ? .title2.bold() : .largeTitle.bold())
                }

                HStack(spacing: 16) {
                    InteractiveShomerMark(style: store.prefs.animStyle, sound: store.prefs.soundStyle, size: 58, startOpen: false)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(snap.managed?.title ?? "\(snap.config.commitment.level.capitalized) commitment")
                            .font(.headline)
                        Text(snap.managed?.detail ?? commitmentDetail(snap.config.commitment.level))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if !snap.isManagedOff("commitment") {
                        Button("Change") { showCommitmentSheet = true }
                            .buttonStyle(.bordered)
                    }
                }
                .padding(18)
                .shomerInteractiveTile(cornerRadius: 18)

                Text("Your time").font(.caption).foregroundStyle(.secondary).padding(.top, 4)
                VStack(spacing: 0) {
                    HStack {
                        VStack(alignment: .leading) {
                            Text("Live timer in the menu bar").font(.headline)
                            Text("Shows 36:12 / 1h while you are on a limited site or app").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Toggle("Live timer in the menu bar", isOn: $menuBarTimer)
                            .labelsHidden()
                    }
                    .padding(14)

                    Divider()

                    HStack {
                        VStack(alignment: .leading) {
                            Text("Break reminder").font(.headline)
                            Text("A notification when one sitting runs long").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Picker("", selection: Binding(
                            get: { store.prefs.nudgeMinutes ?? 20 },
                            set: { store.prefs.nudgeMinutes = $0 }
                        )) {
                            Text("Off").tag(0)
                            ForEach([15, 20, 30, 45, 60], id: \.self) { m in
                                Text("Every \(ShomerFormat.hm(Double(m)))").tag(m)
                            }
                        }
                        .frame(maxWidth: 150)
                    }
                    .padding(14)

                    Divider()

                    HStack {
                        VStack(alignment: .leading) {
                            Text("Daily goal").font(.headline)
                            Text("Your own target for entertainment, below what the limits allow. It never blocks anything.")
                                .font(.caption).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer()
                        Picker("", selection: Binding(
                            get: { store.prefs.goalMinutes ?? 0 },
                            set: { store.prefs.goalMinutes = $0 == 0 ? nil : $0 }
                        )) {
                            Text("None").tag(0)
                            ForEach([60, 90, 120, 150, 180, 240], id: \.self) { m in
                                Text(ShomerFormat.hm(Double(m))).tag(m)
                            }
                        }
                        .frame(maxWidth: 150)
                    }
                    .padding(14)
                }
                .shomerGlass(cornerRadius: 18)

                Text("This computer").font(.caption).foregroundStyle(.secondary).padding(.top, 4)
                VStack(spacing: 0) {
                    HStack {
                        VStack(alignment: .leading) {
                            Text("Computer name").font(.headline)
                            Text("Shown on your iPhone").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        TextField("This Mac", text: $deviceName)
                            .textFieldStyle(.roundedBorder)
                            .frame(maxWidth: 165)
                            .onSubmit { Task { await store.act(.settingsSet(deviceName: deviceName), ok: "Saved") } }
                    }
                    .padding(14)

                    Divider()

                    HStack {
                        VStack(alignment: .leading) {
                            Text("Day starts at").font(.headline)
                            Text(snap.managed?.settingsNote ?? "Limits refill at this time").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if snap.isManagedOff("resetHour") {
                            Text(resetHourLabel(snap.config.resetHour))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.secondary)
                        } else {
                            Picker("", selection: Binding(
                                get: { snap.config.resetHour },
                                set: { h in Task { await store.act(.settingsSet(resetHour: h), ok: "Day reset saved") } }
                            )) {
                                ForEach(0..<13, id: \.self) { h in
                                    Text(resetHourLabel(h)).tag(h)
                                }
                            }
                            .frame(width: 140)
                        }
                    }
                    .padding(14)

                    Divider()

                    HStack {
                        VStack(alignment: .leading) {
                            Text("Lock animation").font(.headline)
                            Text("Tap the lock icon above to replay").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Picker("", selection: $store.prefs.animStyle) {
                            ForEach(LockAnimStyle.allCases) { m in
                                Text(m.title).tag(m)
                            }
                        }
                        .frame(maxWidth: 155)
                    }
                    .padding(14)

                    Divider()

                    HStack {
                        VStack(alignment: .leading) {
                            Text("Lock sound").font(.headline)
                            Text("Mechanical click on lock events").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Picker("", selection: $store.prefs.soundStyle) {
                            ForEach(LockSoundPreset.allCases) { p in
                                Text(p.title).tag(p)
                            }
                        }
                        .frame(maxWidth: 140)
                        Button("Test") {
                            ShomerSoundPlayer.shared.play(store.prefs.soundStyle, unlock: false)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                    }
                    .padding(14)

                    if !snap.isManagedOff("private") {
                        Divider()

                        HStack {
                            VStack(alignment: .leading) {
                                Text("Block private windows").font(.headline)
                                Text("Incognito, InPrivate, and guest windows").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Toggle("", isOn: Binding(
                                get: { snap.config.privateWindows },
                                set: { v in Task { await store.act(.privateSet(on: v), ok: v ? "Private windows blocked" : "Private windows allowed") } }
                            ))
                            .labelsHidden()
                        }
                        .padding(14)
                    }

                    Divider()

                    HStack {
                        VStack(alignment: .leading) {
                            Text("Usage history").font(.headline)
                            Text("Kept locally on this computer").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Export CSV") { exportCSV() }
                            .buttonStyle(.bordered)
                            .controlSize(.large)
                    }
                    .padding(14)

                    if !snap.isManagedOff("uninstall") && snap.uninstallAllowed != true {
                        Divider()

                        HStack {
                            VStack(alignment: .leading) {
                                Text("Uninstall permission").font(.headline)
                                Text("Required before removing Shomer").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Allow") {
                                Task { await store.act(.uninstallRequest(), ok: "Uninstall permission requested") }
                            }
                            .buttonStyle(.bordered)
                        }
                        .padding(14)
                    }
                }
                .shomerGlass(cornerRadius: 18)

                if let svc = snap.managed?.service {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Protection").font(.caption).foregroundStyle(.secondary)
                        VStack(alignment: .leading, spacing: 8) {
                            Text(svc).font(.caption).foregroundStyle(.secondary)
                            if let un = snap.managed?.uninstall {
                                Text(un).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                }
            }
            .padding(.horizontal, narrow ? 14 : 22)
            .padding(.top, narrow ? 10 : 14)
            .padding(.bottom, 22)
        }
        .sheet(isPresented: $showCommitmentSheet) {
            MacCommitmentSheet(snap: snap)
        }
    }

    private func commitmentDetail(_ level: String) -> String {
        switch level {
        case "off": return "Every change applies right away."
        case "firm": return "Tightening applies at once. Loosening a rule asks for your password and waits 15 minutes."
        case "locked": return "Tightening applies at once. Loosening needs your guardian’s password and waits 24 hours."
        default: return "Changes are checked against your commitment."
        }
    }

    private func resetHourLabel(_ h: Int) -> String {
        if h == 0 { return "12:00 AM" }
        if h == 12 { return "12:00 PM" }
        return "\(h):00 AM"
    }

    private func exportCSV() {
        var rows = ["day,limit,minutes"]
        for l in snap.config.limits {
            let hist = snap.history[l.id] ?? []
            let safeName = l.name.replacingOccurrences(of: "\"", with: "\"\"")
            for (idx, mins) in hist.enumerated() {
                let day = idx < snap.days.count ? snap.days[idx] : ""
                rows.append("\(day),\"\(safeName)\",\(mins)")
            }
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = "shomer-\(snap.state.day).csv"
        if panel.runModal() == .OK, let url = panel.url {
            try? rows.joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
            store.showToast("Exported \(max(0, rows.count - 1)) rows")
        }
    }
}

private struct MacCommitmentSheet: View {
    @Environment(MacStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let snap: ShomerSnapshot

    @State private var level: String
    @State private var secret = ""

    init(snap: ShomerSnapshot) {
        self.snap = snap
        _level = State(initialValue: snap.config.commitment.level)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Commitment level").font(.title2.bold())
            Picker("Level", selection: $level) {
                Text("Off").tag("off")
                Text("Firm (15m wait + password)").tag("firm")
                Text("Locked (24h wait + guardian)").tag("locked")
            }
            .pickerStyle(.radioGroup)

            if level == "firm" || level == "locked" {
                SecureField(
                    level == "locked" ? "New guardian password (optional if already set)" : "New password (optional if already set)",
                    text: $secret
                )
                .textFieldStyle(.roundedBorder)
                Text("Minimum 4 characters if setting or rotating a password.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button("Save") {
                    let pw = level == "firm" && !secret.isEmpty ? secret : nil
                    let gd = level == "locked" && !secret.isEmpty ? secret : nil
                    dismiss()
                    Task { await store.act(.commitSet(level: level, newPassword: pw, newGuardian: gd), ok: "Commitment updated") }
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(24)
        .frame(width: 400)
    }
}
