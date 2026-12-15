import SwiftUI

/// Focus blocks every limited site on the Mac at once, for a while or until a time. It ends on its own.
struct PhoneFocusView: View {
    @Environment(PhoneStore.self) private var store
    let snap: ShomerSnapshot
    @State private var untilMode = false
    @State private var minutes = 25
    @State private var targetDate = Calendar.current.date(byAdding: .hour, value: 1, to: .now) ?? .now

    private static let presets = [25, 45, 60, 90, 120, 240]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let f = snap.state.focus {
                        running(f)
                    } else {
                        setup
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .shomerPage("Focus")
            .refreshable { await store.refresh() }
        }
    }

    // MARK: - Running

    private func running(_ f: FocusSession) -> some View {
        VStack(spacing: 18) {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                let leftMs = max(0, f.end - ctx.date.timeIntervalSince1970 * 1000)
                let pct = f.minutes > 0 ? leftMs / (f.minutes * 60_000) : 0
                ZStack {
                    ShomerRing(progress: pct, lineWidth: 16)
                        .frame(width: 220, height: 220)
                    VStack(spacing: 4) {
                        Text(ShomerFormat.clock(leftMs))
                            .font(.system(size: 44, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                        Text("until \(ShomerFormat.timeOf(f.end))")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
            }

            blockedPreview(title: "Blocked on \(snap.config.deviceName) right now")

            if store.canLoosen() {
                Button(role: .destructive) {
                    Task { await store.act(.focusEnd(), ok: "Focus ended") }
                } label: {
                    Text(snap.config.commitment.level == "off" ? "End Focus" : "End early")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
            } else {
                Label("It ends on its own. Ending early needs the password on \(snap.config.deviceName).", systemImage: "lock.fill")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    // MARK: - Setup

    private var setup: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Blocks every limited site on \(snap.config.deviceName) right away. It ends on its own.")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            Picker("How long", selection: $untilMode) {
                Text("For a while").tag(false)
                Text("Until a time").tag(true)
            }
            .pickerStyle(.segmented)

            if untilMode {
                VStack(spacing: 12) {
                    DatePicker("Until", selection: $targetDate, displayedComponents: .hourAndMinute)
                        .datePickerStyle(.wheel)
                        .labelsHidden()
                        .frame(maxWidth: .infinity)
                    HStack(spacing: 8) {
                        quickTime("Next hour") {
                            var c = Calendar.current.dateComponents([.year, .month, .day, .hour], from: .now)
                            c.hour = (c.hour ?? 0) + 1
                            return Calendar.current.date(from: c)
                        }
                        quickTime("9 PM") { Calendar.current.date(bySettingHour: 21, minute: 0, second: 0, of: .now) }
                        quickTime("11 PM") { Calendar.current.date(bySettingHour: 23, minute: 0, second: 0, of: .now) }
                    }
                }
                .padding(14)
                .shomerGlass(cornerRadius: 22)
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                    ForEach(Self.presets, id: \.self) { m in
                        let sel = minutes == m
                        Button {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                            minutes = m
                        } label: {
                            Text(ShomerFormat.hm(Double(m)))
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .frame(height: 54)
                                .foregroundStyle(sel ? Color.white : Color.primary)
                                .background(sel ? ShomerColors.accent : Color.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                Stepper(value: $minutes, in: 5...720, step: 5) {
                    HStack {
                        Text("Exactly")
                        Spacer()
                        Text(ShomerFormat.hm(Double(minutes))).monospacedDigit().foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .shomerGlass(cornerRadius: 18)
            }

            let end = endDate
            Button {
                let untilMs = untilMode ? end.timeIntervalSince1970 * 1000 : nil
                let mins = untilMode ? max(1, end.timeIntervalSinceNow / 60) : Double(minutes)
                Task { await store.act(.focusStart(minutes: mins, untilMs: untilMs), ok: "Focus is on until \(ShomerFormat.timeOf(end.timeIntervalSince1970 * 1000))") }
            } label: {
                VStack(spacing: 2) {
                    Text("Start Focus").font(.headline)
                    Text("Ends at \(ShomerFormat.timeOf(end.timeIntervalSince1970 * 1000))").font(.caption).opacity(0.85)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 56)
            }
            .buttonStyle(.borderedProminent)

            blockedPreview(title: "What it blocks")
        }
    }

    private var endDate: Date {
        guard untilMode else { return Date().addingTimeInterval(Double(minutes) * 60) }
        let cal = Calendar.current
        let comps = cal.dateComponents([.hour, .minute], from: targetDate)
        var next = cal.nextDate(after: .now, matching: comps, matchingPolicy: .nextTime) ?? .now.addingTimeInterval(3600)
        if next.timeIntervalSinceNow < 60 { next = cal.date(byAdding: .day, value: 1, to: next) ?? next }
        return next
    }

    private func quickTime(_ title: String, _ make: @escaping () -> Date?) -> some View {
        Button(title) { if let d = make() { targetDate = d } }
            .buttonStyle(.bordered)
            .frame(maxWidth: .infinity)
    }

    /// The limited sites Focus covers, as icons, so it is clear what "every limited site" means.
    @ViewBuilder
    private func blockedPreview(title: String) -> some View {
        let sites = Array(Set(snap.config.limits.flatMap(\.sites))).sorted()
        if !sites.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text(title).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 8)], alignment: .leading, spacing: 8) {
                    ForEach(sites, id: \.self) { d in
                        HStack(spacing: 6) {
                            SiteIconView(domain: d, url: store.iconURL(for: d), size: 18)
                            Text(ShomerFormat.siteName(d)).font(.caption.weight(.medium)).lineLimit(1)
                            Spacer(minLength: 0)
                        }
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .shomerGlass(cornerRadius: 22)
        }
    }
}
