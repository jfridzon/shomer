import SwiftUI

struct PhoneSettingsView: View {
    @Environment(PhoneStore.self) private var store
    let snap: ShomerSnapshot
    @State private var confirmUnpair = false

    var body: some View {
        @Bindable var store = store
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    PhonePageHeader(title: "Settings", isOpen: snap.state.focus == nil)

                    HStack(spacing: 14) {
                        InteractiveShomerMark(style: store.prefs.animStyle, sound: store.prefs.soundStyle, size: 64, startOpen: false)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(snap.managed?.title ?? "\(snap.config.commitment.level.capitalized) commitment")
                                .font(.headline)
                            Text(snap.managed?.detail ?? "Changes sync with your computer.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .padding(16)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Computer")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 4)

                        VStack(spacing: 0) {
                            if snap.isManagedOff("adult") {
                                HStack {
                                    Text("Adult filter")
                                    Spacer()
                                    Text(snap.config.adult.on ? "Always on" : "Off")
                                        .foregroundStyle(.secondary)
                                }
                                .padding(14)
                            } else {
                                Toggle("Adult filter", isOn: Binding(
                                    get: { snap.config.adult.on },
                                    set: { v in Task { await store.act(.adultSet(on: v), ok: v ? "Adult filter on" : "Adult filter off") } }
                                ))
                                .padding(14)
                            }
                            if !snap.isManagedOff("private") {
                                Divider()
                                Toggle("Block private windows", isOn: Binding(
                                    get: { snap.config.privateWindows },
                                    set: { v in Task { await store.act(.privateSet(on: v), ok: v ? "Private windows blocked" : "Private windows allowed") } }
                                ))
                                .padding(14)
                            }
                            Divider()
                            HStack {
                                Text("Connected through")
                                Spacer()
                                let via = [store.pairing?.l != nil ? "Wi-Fi" : nil, store.pairing?.g != nil ? "GitHub" : nil].compactMap { $0 }.joined(separator: " & ")
                                Text(via.isEmpty ? "Unknown" : via).foregroundStyle(.secondary)
                            }
                            .padding(14)
                        }
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("This iPhone")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 4)

                        VStack(spacing: 0) {
                            HStack {
                                Text("Phone name")
                                Spacer()
                                TextField("Phone name", text: $store.prefs.phoneName)
                                    .multilineTextAlignment(.trailing)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(14)

                            Divider()
                            Toggle(isOn: Binding(
                                get: { store.prefs.liveTimerEnabled },
                                set: { on in
                                    store.prefs.liveTimerEnabled = on
                                    if let snap = store.snapshot { Task { await ShomerLiveActivity.syncSession(with: snap) } }
                                }
                            )) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Live timer")
                                    Text("On the Lock Screen while you are on a limited site on your Mac.")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            .tint(ShomerColors.accent)
                            .padding(14)

                            Divider()
                            HStack {
                                Text("Lock animation")
                                Spacer()
                                Picker("Lock animation", selection: $store.prefs.animStyle) {
                                    ForEach(LockAnimStyle.allCases) { m in
                                        Text(m.title).tag(m)
                                    }
                                }
                                .labelsHidden()
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)

                            Divider()
                            HStack {
                                Text("Lock sound")
                                Spacer()
                                Picker("Lock sound", selection: $store.prefs.soundStyle) {
                                    ForEach(LockSoundPreset.allCases) { p in
                                        Text(p.title).tag(p)
                                    }
                                }
                                .labelsHidden()
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)

                            Divider()
                            Button {
                                ShomerSoundPlayer.shared.play(store.prefs.soundStyle, unlock: false)
                            } label: {
                                HStack {
                                    Text("Test lock sound").foregroundStyle(ShomerColors.accent)
                                    Spacer()
                                }
                                .padding(14)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }

                    Button(role: .destructive) {
                        confirmUnpair = true
                    } label: {
                        Text("Unpair this phone")
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(14)
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 16)
            }
            .shomerPhonePage()
            .alert("Unpair from \(snap.config.deviceName)?", isPresented: $confirmUnpair) {
                Button("Unpair", role: .destructive) { store.unpair() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Pair again by scanning the code on \(snap.config.deviceName).")
            }
        }
    }
}
