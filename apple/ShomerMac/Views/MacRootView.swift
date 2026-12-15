import SwiftUI

public struct MacRootView: View {
    @Environment(MacStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme

    public init() {}

    public var body: some View {
        @Bindable var store = store
        GeometryReader { geo in
            let compact = geo.size.width < 680
            let detailWidth = compact ? geo.size.width : max(340, geo.size.width - 210)
            ZStack(alignment: .bottom) {
                if let snap = store.snapshot {
                    if compact {
                        compactShell(snap, detailWidth: detailWidth)
                    } else {
                        NavigationSplitView {
                            sidebar(snap)
                                .navigationSplitViewColumnWidth(min: 185, ideal: 210, max: 240)
                        } detail: {
                            detailView(snap, detailWidth: detailWidth)
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .ignoresSafeArea(.container, edges: .top)
                                .background(ShomerAmbientBackdrop())
                        }
                    }
                } else {
                    loadingOrError
                }

                if let toast = store.toastText {
                    Text(toast)
                        .font(.callout.weight(.semibold))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(.ultraThinMaterial, in: Capsule())
                        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.08)))
                        .shadow(radius: 12, y: 6)
                        .padding(.bottom, compact ? 74 : 18)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .animation(.shomer, value: store.toastText)
        .tint(ShomerColors.accent)
        .toggleStyle(.switch)
        .sheet(item: $store.authPrompt) { prompt in
            MacAuthSheet(prompt: prompt)
        }
    }

    @ViewBuilder
    private func compactShell(_ snap: ShomerSnapshot, detailWidth: CGFloat) -> some View {
        VStack(spacing: 0) {
            ZStack {
                InteractiveShomerMark(style: store.prefs.animStyle, sound: store.prefs.soundStyle, size: 34, startOpen: snap.state.focus == nil)
                    .offset(y: -2)

                HStack {
                    Color.clear.frame(width: 70, height: 1)
                    Spacer()
                    Button {
                        store.section = .settings
                    } label: {
                        let shut = snap.config.commitment.level != "off" || snap.state.focus != nil
                        Text(snap.state.focus != nil ? "Focus" : (snap.managed?.short ?? snap.config.commitment.level.capitalized))
                            .font(.caption2.weight(.semibold))
                            .lineLimit(1)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background((shut ? ShomerColors.accent : Color.primary).opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 8)
            .padding(.bottom, 6)
            .background(.ultraThinMaterial)

            Divider()

            detailView(snap, detailWidth: detailWidth)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(ShomerAmbientBackdrop())

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(MacSection.allCases) { sec in
                        let selected = store.section == sec
                        Button {
                            store.section = sec
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: sec.icon)
                                    .font(.callout.weight(.semibold))
                                if selected {
                                    Text(sec.title)
                                        .font(.caption.weight(.semibold))
                                        .lineLimit(1)
                                }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .foregroundStyle(selected ? .white : .secondary)
                            .shomerGlassPill(accented: selected)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
            }
            .shomerGlass(cornerRadius: 24, interactive: true)
            .padding(.horizontal, 12)
            .padding(.bottom, 10)
        }
    }

    @ViewBuilder
    private func sidebar(_ snap: ShomerSnapshot) -> some View {
        @Bindable var store = store
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                InteractiveShomerMark(style: store.prefs.animStyle, sound: store.prefs.soundStyle, size: 46, startOpen: false)
                Text("Shomer")
                    .font(.title.bold())
                    .foregroundStyle(ShomerColors.accent)
                    .offset(y: 4)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.top, 4)

            VStack(spacing: 3) {
                ForEach(MacSection.allCases) { sec in
                    let selected = store.section == sec
                    Button {
                        store.section = sec
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: sec.icon)
                                .font(.body.weight(.medium))
                                .frame(width: 20)
                                .foregroundStyle(selected ? Color.white : (colorScheme == .dark ? Color.white.opacity(0.68) : Color.black.opacity(0.56)))
                            Text(sec.title)
                                .font(.body.weight(selected ? .semibold : .regular))
                                .foregroundStyle(selected ? Color.white : (colorScheme == .dark ? Color.white.opacity(0.92) : Color.black.opacity(0.88)))
                            Spacer()
                            if let badge = badgeCount(for: sec, in: snap) {
                                Text("\(badge)")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(selected ? Color.white.opacity(0.9) : (colorScheme == .dark ? Color.white.opacity(0.6) : Color.black.opacity(0.5)))
                                    .monospacedDigit()
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(selected ? ShomerColors.accent : Color.clear)
                        )
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            Spacer(minLength: 0)

            Button {
                store.section = .settings
            } label: {
                HStack(spacing: 10) {
                    let shut = snap.config.commitment.level != "off" || snap.state.focus != nil
                    ShomerMarkView(isOpen: !shut, style: store.prefs.animStyle, animatedHeadroom: false)
                        .frame(height: 24)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(snap.state.focus != nil ? "Focus on" : (snap.managed?.title ?? "\(snap.config.commitment.level.capitalized) commitment"))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(colorScheme == .dark ? Color.white : Color.black)
                            .lineLimit(1)
                        Text(snap.state.focus.map { "Until \(ShomerFormat.timeOf($0.end))" } ?? (snap.managed?.short ?? commitmentShort(snap.config.commitment.level)))
                            .font(.caption)
                            .foregroundStyle(colorScheme == .dark ? Color.white.opacity(0.65) : Color.black.opacity(0.55))
                            .lineLimit(1)
                    }
                    Spacer()
                }
                .padding(10)
                .shomerInteractiveTile(cornerRadius: 14)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 10)
            .padding(.bottom, 10)
        }
    }

    @ViewBuilder
    private func detailView(_ snap: ShomerSnapshot, detailWidth: CGFloat) -> some View {
        Group {
            switch store.section {
            case .today: MacTodayView(snap: snap, availableWidth: detailWidth)
            case .insights: MacInsightsView(snap: snap, availableWidth: detailWidth)
            case .limits: MacLimitsView(snap: snap, availableWidth: detailWidth)
            case .blocked: MacBlockedView(snap: snap, availableWidth: detailWidth)
            case .phone: MacPhoneView(snap: snap, availableWidth: detailWidth)
            case .settings: MacSettingsView(snap: snap, availableWidth: detailWidth)
            }
        }
        .transaction { $0.animation = nil }
    }

    private func commitmentShort(_ level: String) -> String {
        switch level {
        case "off": return "Changes apply right away"
        case "firm": return "Loosening needs your password"
        case "locked": return "Loosening needs your guardian"
        default: return ""
        }
    }

    private func badgeCount(for sec: MacSection, in snap: ShomerSnapshot) -> Int? {
        switch sec {
        case .limits: return snap.config.limits.isEmpty ? nil : snap.config.limits.count
        case .blocked:
            let c = snap.config.blocked.filter(\.on).count
            return c == 0 ? nil : c
        case .phone: return snap.config.phones.isEmpty ? nil : snap.config.phones.count
        default: return nil
        }
    }

    private var loadingOrError: some View {
        VStack(spacing: 14) {
            InteractiveShomerMark(style: store.prefs.animStyle, sound: store.prefs.soundStyle, size: 78, startOpen: true)
            Text(store.errorText ?? "Connecting to Shomer…")
                .font(.headline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 360)
            Button("Try again") {
                Task { await store.refresh() }
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(40)
    }
}

struct MacAuthSheet: View {
    @Environment(MacStore.self) private var store
    let prompt: AuthPrompt
    @State private var password = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(prompt.auth == "guardian" ? "Your guardian’s password" : "Your password")
                .font(.title2.bold())
            Text("\(prompt.summary). \(prompt.auth == "guardian" ? "Hand the computer to your guardian to type it." : "")")
                .font(.callout)
                .foregroundStyle(.secondary)

            SecureField("Password", text: $password)
                .textFieldStyle(.roundedBorder)
                .onSubmit { submit() }

            if let err = store.authError {
                Text(err).font(.caption).foregroundStyle(ShomerColors.bad)
            }

            HStack {
                Spacer()
                Button("Cancel") { store.authPrompt = nil }
                    .keyboardShortcut(.cancelAction)
                Button(store.authSubmitting ? "Checking…" : "Continue") { submit() }
                    .buttonStyle(.borderedProminent)
                    .disabled(password.isEmpty || store.authSubmitting)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 400)
    }

    private func submit() {
        guard !password.isEmpty else { return }
        Task { await store.submitAuth(password: password) }
    }
}
