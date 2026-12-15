import SwiftUI

struct PhoneRootView: View {
    @Environment(PhoneStore.self) private var store

    var body: some View {
        @Bindable var store = store
        ZStack(alignment: .bottom) {
            if store.pairing == nil {
                PhonePairOnboardingView()
            } else if let snap = store.snapshot {
                TabView(selection: $store.tab) {
                    Tab("Today", systemImage: "gauge.with.dots.needle.33percent", value: "today") {
                        PhoneTodayView(snap: snap)
                    }
                    if !snap.isManagedOff("focus") {
                        Tab("Focus", systemImage: "scope", value: "focus") {
                            PhoneFocusView(snap: snap)
                        }
                    }
                    Tab("Limits", systemImage: "timer", value: "limits") {
                        PhoneLimitsView(snap: snap)
                    }
                    Tab("Insights", systemImage: "chart.xyaxis.line", value: "insights") {
                        PhoneInsightsView(snap: snap)
                    }
                    Tab("Settings", systemImage: "gearshape", value: "settings") {
                        PhoneSettingsView(snap: snap)
                    }
                }
            } else {
                connectingView
            }

            if let toast = store.toastText {
                Text(toast)
                    .font(.subheadline.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .shomerGlass(cornerRadius: 22)
                    .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 92)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.shomer, value: store.toastText)
        .tint(ShomerColors.accent)
        .sheet(item: $store.authPrompt) { prompt in
            PhoneAuthSheet(prompt: prompt)
        }
    }

    private var connectingView: some View {
        VStack(spacing: 16) {
            InteractiveShomerMark(style: store.prefs.animStyle, sound: store.prefs.soundStyle, size: 112, startOpen: true)
            Text("Shomer")
                .font(.largeTitle.bold())
                .foregroundStyle(ShomerColors.accent)
            Text(store.errorText ?? "Connecting to \(store.pairing?.n ?? "your computer")…")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)
            if store.errorText != nil {
                Text("Your iPhone and \(store.pairing?.n ?? "the computer") need the same Wi-Fi, unless GitHub sync is on.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 36)
            }
            HStack(spacing: 12) {
                Button("Try again") { Task { await store.refresh() } }
                    .buttonStyle(.borderedProminent)
                Button("Unpair", role: .destructive) { store.unpair() }
                    .buttonStyle(.bordered)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(ShomerAmbientBackdrop())
    }
}

// MARK: - Pairing

struct PhonePairOnboardingView: View {
    @Environment(PhoneStore.self) private var store
    @State private var showScanner = false
    @State private var showPaste = false
    @State private var pasteText = ""
    @State private var pairingError: String?
    @State private var pairingBusy = false

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                Spacer(minLength: 36)
                InteractiveShomerMark(style: store.prefs.animStyle, sound: store.prefs.soundStyle, size: 120, startOpen: true)

                VStack(spacing: 8) {
                    Text("Shomer").font(.largeTitle.bold())
                    Text("Your Mac’s limits, Focus and live timer, in your pocket.")
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }

                VStack(alignment: .leading, spacing: 14) {
                    step(1, "Open Shomer on your Mac and go to Phone.")
                    step(2, "Turn on Same Wi-Fi (or GitHub to reach it from anywhere).")
                    step(3, "Click Show pairing code and scan it here.")
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .shomerGlass(cornerRadius: 22)

                VStack(spacing: 10) {
                    Button {
                        showScanner = true
                    } label: {
                        Label(pairingBusy ? "Pairing…" : "Scan the pairing code", systemImage: "qrcode.viewfinder")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .frame(height: 50)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(pairingBusy)

                    Button(showPaste ? "Hide" : "Paste a pairing link instead") {
                        withAnimation(.shomer) { showPaste.toggle() }
                    }
                    .font(.subheadline)
                }

                if showPaste {
                    HStack {
                        TextField("https://…#p=…", text: $pasteText)
                            .textFieldStyle(.roundedBorder)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Button("Connect") { pairRaw(pasteText) }
                            .buttonStyle(.bordered)
                            .disabled(pasteText.isEmpty || pairingBusy)
                    }
                    .transition(.opacity)
                }

                if let err = pairingError {
                    Label(err, systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote)
                        .foregroundStyle(ShomerColors.bad)
                }
            }
            .padding(24)
        }
        .background(ShomerAmbientBackdrop())
        .sheet(isPresented: $showScanner) {
            NavigationStack {
                QRScannerView(
                    onCode: { code in
                        showScanner = false
                        pairRaw(code)
                    },
                    onError: { err in
                        showScanner = false
                        pairingError = err
                    }
                )
                .ignoresSafeArea()
                .navigationTitle("Scan the pairing code")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { showScanner = false }
                    }
                }
            }
        }
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("\(n)")
                .font(.subheadline.bold())
                .foregroundStyle(.white)
                .frame(width: 24, height: 24)
                .background(ShomerColors.accent, in: Circle())
            Text(text).font(.subheadline)
        }
    }

    private func pairRaw(_ raw: String) {
        guard let payload = PairingPayload.parse(from: raw) else {
            pairingError = "That is not a Shomer pairing code."
            return
        }
        pairingError = nil
        pairingBusy = true
        Task {
            let err = await store.pair(with: payload)
            pairingBusy = false
            if let err { pairingError = err }
        }
    }
}

// MARK: - Password

struct PhoneAuthSheet: View {
    @Environment(PhoneStore.self) private var store
    let prompt: PhoneAuthPrompt
    @State private var password = ""
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("Password", text: $password)
                        .focused($focused)
                        .submitLabel(.go)
                        .onSubmit(submit)
                    if let err = store.authError {
                        Label(err, systemImage: "exclamationmark.triangle.fill")
                            .font(.footnote)
                            .foregroundStyle(ShomerColors.bad)
                    }
                } header: {
                    Text(prompt.summary)
                } footer: {
                    Text(prompt.auth == "guardian"
                         ? "This loosens a rule, so it needs your guardian’s password. Hand them the phone."
                         : "This loosens a rule, so it needs your password.")
                }
            }
            .navigationTitle(prompt.auth == "guardian" ? "Guardian’s password" : "Your password")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { store.authPrompt = nil }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(store.authSubmitting ? "Checking…" : "Continue", action: submit)
                        .disabled(password.isEmpty || store.authSubmitting)
                }
            }
            .onAppear { focused = true }
        }
        .presentationDetents([.medium])
    }

    private func submit() {
        guard !password.isEmpty else { return }
        Task { await store.submitAuth(password: password) }
    }
}

// MARK: - Shared pieces

/// The page background and title every tab shares: the soft Shomer backdrop under a native large title.
extension View {
    func shomerPage(_ title: String) -> some View {
        modifier(PhonePageChrome(title: title))
    }
}

/// Every tab: the backdrop, the large title, and the Shomer lock centered at the top (tap it to replay the lock).
private struct PhonePageChrome: ViewModifier {
    @Environment(PhoneStore.self) private var store
    let title: String

    func body(content: Content) -> some View {
        content
            .background(ShomerAmbientBackdrop())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                if #available(iOS 26.0, *) {
                    ToolbarItem(placement: .principal) { mark }
                        .sharedBackgroundVisibility(.hidden)
                } else {
                    ToolbarItem(placement: .principal) { mark }
                }
            }
    }

    private var mark: some View {
        InteractiveShomerMark(style: store.prefs.animStyle, sound: store.prefs.soundStyle, size: 40,
                              startOpen: store.snapshot?.state.focus == nil)
            .accessibilityLabel("Shomer")
    }
}

/// A small label over a group of cards, like a List section header.
struct PhoneSectionTitle: View {
    let text: String
    var trailing: String? = nil

    init(_ text: String, trailing: String? = nil) {
        self.text = text
        self.trailing = trailing
    }

    var body: some View {
        HStack {
            Text(text)
            Spacer()
            if let trailing { Text(trailing) }
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 6)
        .padding(.top, 6)
    }
}

/// Where the phone gets its data from: "Wi-Fi · just now". Tap to refresh.
struct PhoneConnectionPill: View {
    @Environment(PhoneStore.self) private var store

    var body: some View {
        Button {
            Task { await store.refresh() }
        } label: {
            HStack(spacing: 5) {
                Circle()
                    .fill(store.errorText == nil ? ShomerColors.ok : ShomerColors.warn)
                    .frame(width: 7, height: 7)
                Text(store.errorText == nil ? (store.via?.rawValue ?? "Synced") : "Offline")
                    .font(.caption.weight(.semibold))
            }
        }
        .accessibilityLabel("Connection: \(store.connectionText). Tap to refresh.")
    }
}
