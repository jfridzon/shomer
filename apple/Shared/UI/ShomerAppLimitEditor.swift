import SwiftUI

/// "Trial" next to an app limit that is still a test.
public struct TrialBadge: View {
    public init() {}
    public var body: some View {
        Text("TRIAL")
            .font(.system(size: 9, weight: .bold))
            .tracking(0.6)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .foregroundStyle(ShomerColors.warn)
            .background(ShomerColors.warn.opacity(0.14), in: Capsule())
    }
}

/// The limit on a Mac app (Stremio). Simpler than a site limit: minutes a day, more time today, pause, and ending the
/// trial. While it is a trial nothing here asks for a password.
public struct AppLimitEditor: View {
    @Environment(\.dismiss) private var dismiss
    let limit: LimitConfig
    let status: LimitStatus?
    let act: (ShomerCommand, String?) async -> Void

    @State private var minutes: Double
    @State private var confirmLock = false

    public init(limit: LimitConfig, status: LimitStatus?, act: @escaping (ShomerCommand, String?) async -> Void) {
        self.limit = limit
        self.status = status
        self.act = act
        _minutes = State(initialValue: Double(limit.minutes))
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 10) {
                    Image(systemName: "play.rectangle.fill")
                        .font(.title2)
                        .foregroundStyle(ShomerColors.accent)
                    Text(limit.name).font(.title2.bold())
                    if limit.isTrial { TrialBadge() }
                    Spacer()
                }

                Text(limit.isTrial
                     ? "A test run. Time counts in the \(limit.name) app on your Mac (and on its website), the app closes when the time is up, during Focus and during the curfew. While it is a trial, every change here applies right away with no password."
                     : "Protected. Less time applies right away; more time, a pause or another trial needs your guardian's password, on the computer.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                if let st = status {
                    HStack {
                        Text("Today").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        Spacer()
                        Text("\(ShomerFormat.stopwatch(st.usedSec)) of \(ShomerFormat.limitShort(st.allowedSec))")
                            .font(.headline).monospacedDigit()
                    }
                    ProgressView(value: st.allowedSec > 0 ? min(1, st.usedSec / st.allowedSec) : 0)
                        .tint(st.leftSec <= 300 ? ShomerColors.warn : ShomerColors.accent)
                }

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Time per day").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        Spacer()
                        Text(ShomerFormat.hm(minutes)).font(.headline).monospacedDigit()
                    }
                    Slider(value: $minutes, in: 15...300, step: 15)
                    HStack {
                        ForEach([45, 60, 90, 120, 180], id: \.self) { m in
                            Button(ShomerFormat.hm(Double(m))) { minutes = Double(m) }
                                .buttonStyle(.bordered)
                                .tint(Int(minutes) == m ? ShomerColors.accent : .secondary)
                        }
                    }
                }

                Button {
                    send(.limitUpdate(id: limit.id, minutes: Int(minutes)), ok: "\(limit.name): \(ShomerFormat.hm(minutes)) a day")
                } label: {
                    Text("Save").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(Int(minutes) == limit.minutes)

                HStack {
                    Button("+15 min today") { send(.limitExtend(id: limit.id, minutes: 15), ok: "15 more minutes today") }
                    Spacer()
                    Button(limit.isTrial ? "Pause limit" : "Remove limit", role: .destructive) {
                        send(.limitRemove(id: limit.id), ok: "\(limit.name) limit paused")
                    }
                }
                .buttonStyle(.bordered)

                if limit.isTrial {
                    Divider()
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Does it work?").font(.headline)
                        Text("When you are happy with it, end the trial: the limit stays as it is and from then on loosening it needs the password, like every other limit.")
                            .font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Button("End trial and protect it") { confirmLock = true }
                            .buttonStyle(.bordered)
                            .tint(ShomerColors.accent)
                    }
                }
            }
            .padding(24)
        }
        .confirmationDialog("Protect the \(limit.name) limit?", isPresented: $confirmLock, titleVisibility: .visible) {
            Button("End trial") { send(.appTrial(id: limit.id, trial: false), ok: "\(limit.name) limit is now protected") }
            Button("Keep testing", role: .cancel) {}
        } message: {
            Text("\(ShomerFormat.hm(Double(limit.minutes))) a day. After this, more time needs the guardian's password.")
        }
    }

    private func send(_ cmd: ShomerCommand, ok: String) {
        dismiss()
        Task { await act(cmd, ok) }
    }
}
