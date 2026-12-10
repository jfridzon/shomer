import SwiftUI

struct PhoneRootView: View {
    @Environment(PhoneStore.self) private var store
    @State private var tab: String = ProcessInfo.processInfo.environment["SHOMER_TAB"] ?? "today"

    var body: some View {
        @Bindable var store = store
        ZStack(alignment: .bottom) {
            if store.pairing == nil {
                PhonePairOnboardingView()
            } else if let snap = store.snapshot {
                TabView(selection: $tab) {
                    PhoneTodayView(snap: snap)
                        .tabItem { Label("Today", systemImage: "gauge.with.dots.needle.33percent") }
                        .tag("today")

                    if !snap.isManagedOff("focus") {
                        PhoneFocusView(snap: snap)
                            .tabItem { Label("Focus", systemImage: "scope") }
                            .tag("focus")
                    }

                    PhoneLimitsView(snap: snap)
                        .tabItem { Label("Limits", systemImage: "timer") }
                        .tag("limits")

                    PhoneInsightsView(snap: snap)
                        .tabItem { Label("Insights", systemImage: "chart.xyaxis.line") }
                        .tag("insights")

                    PhoneSettingsView(snap: snap)
                        .tabItem { Label("Settings", systemImage: "gearshape") }
                        .tag("settings")
                }
            } else {
                connectingView
            }

            if let toast = store.toastText {
                Text(toast)
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08)))
                    .shadow(radius: 10, y: 4)
                    .padding(.bottom, 64)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.shomer, value: store.toastText)
        .tint(ShomerColors.accent)
        .background(ShomerAmbientBackdrop())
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

            HStack(spacing: 12) {
                Button("Try again") { Task { await store.refresh() } }
                    .buttonStyle(.borderedProminent)
                Button("Unpair", role: .destructive) { store.unpair() }
                    .buttonStyle(.bordered)
            }
        }
    }
}

struct PhonePairOnboardingView: View {
    @Environment(PhoneStore.self) private var store
    @State private var showScanner = false
    @State private var pasteText = ""
    @State private var pairingError: String?
    @State private var pairingBusy = false

    var body: some View {
        ScrollView {
            VStack(spacing: 22) {
                Spacer(minLength: 28)
                InteractiveShomerMark(style: store.prefs.animStyle, sound: store.prefs.soundStyle, size: 124, startOpen: true)

                VStack(spacing: 6) {
                    Text("Shomer").font(.largeTitle.bold())
                    Text("Control your Mac’s time limits, sub-limits and Focus straight from your iPhone.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("Pair with your Mac").font(.headline)
                    Text("1. Open Shomer on your Mac → Phone.\n2. Turn on Same Wi-Fi or GitHub.\n3. Tap “Show pairing code” and scan it.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(18)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))

                Button {
                    showScanner = true
                } label: {
                    Label("Scan QR Code", systemImage: "qrcode.viewfinder")
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                }
                .buttonStyle(.borderedProminent)
                .disabled(pairingBusy)

                VStack(alignment: .leading, spacing: 8) {
                    Text("Or paste pairing link").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    HStack {
                        TextField("https://...#p=...", text: $pasteText)
                            .textFieldStyle(.roundedBorder)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Button("Connect") { pairRaw(pasteText) }
                            .buttonStyle(.bordered)
                            .disabled(pasteText.isEmpty || pairingBusy)
                    }
                }

                if let err = pairingError {
                    Text(err).font(.caption).foregroundStyle(ShomerColors.bad)
                }
            }
            .padding(24)
        }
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
                .navigationTitle("Scan Pairing Code")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { showScanner = false }
                    }
                }
            }
        }
    }

    private func pairRaw(_ raw: String) {
        guard let payload = PairingPayload.parse(from: raw) else {
            pairingError = "That does not look like a Shomer pairing code."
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

struct PhoneAuthSheet: View {
    @Environment(PhoneStore.self) private var store
    let prompt: PhoneAuthPrompt
    @State private var password = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("\(prompt.summary). \(prompt.auth == "guardian" ? "Hand the phone to your guardian." : "")")
                        .foregroundStyle(.secondary)
                    SecureField("Password", text: $password)
                    if let err = store.authError {
                        Text(err).font(.caption).foregroundStyle(ShomerColors.bad)
                    }
                }
            }
            .navigationTitle(prompt.auth == "guardian" ? "Guardian’s password" : "Your password")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { store.authPrompt = nil }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(store.authSubmitting ? "Checking…" : "Continue") {
                        Task { await store.submitAuth(password: password) }
                    }
                    .disabled(password.isEmpty || store.authSubmitting)
                }
            }
        }
    }
}

struct PhonePageHeader: View {
    let title: String
    @Environment(PhoneStore.self) private var store
    let isOpen: Bool
    var counting: Bool = false

    var body: some View {
        ZStack {
            InteractiveShomerMark(style: store.prefs.animStyle, sound: store.prefs.soundStyle, size: 42, startOpen: isOpen)
                .offset(y: -3)

            HStack {
                Text(title)
                    .font(.title2.bold())
                    .lineLimit(1)
                    .fixedSize()
                Spacer()
                if counting {
                    Circle()
                        .fill(ShomerColors.ok)
                        .frame(width: 8, height: 8)
                }
            }
        }
        .frame(height: 46)
    }
}

extension View {
    func shomerPhonePage() -> some View {
        self
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .top, spacing: 0) {
                Color.black
                    .frame(height: 1)
                    .frame(maxWidth: .infinity)
                    .background(Color.black.ignoresSafeArea(edges: .top))
            }
    }
}
