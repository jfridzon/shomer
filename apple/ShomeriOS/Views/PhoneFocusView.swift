import SwiftUI

struct PhoneFocusView: View {
    @Environment(PhoneStore.self) private var store
    let snap: ShomerSnapshot
    @State private var mode = "duration"
    @State private var duration: Double = 25
    @State private var customText = "25"
    @State private var targetDate = Calendar.current.date(byAdding: .hour, value: 1, to: .now) ?? .now
    @FocusState private var customFieldFocused: Bool

    private var resolvedUntil: Date {
        let cal = Calendar.current
        let comps = cal.dateComponents([.hour, .minute], from: targetDate)
        let now = Date()
        var candidate = cal.nextDate(after: now, matching: comps, matchingPolicy: .nextTime, direction: .forward) ?? now.addingTimeInterval(3600)
        if candidate.timeIntervalSince(now) < 60 {
            candidate = cal.date(byAdding: .day, value: 1, to: candidate) ?? candidate
        }
        return candidate
    }

    private var activeEndDate: Date {
        if mode == "until" { return resolvedUntil }
        let secs = max(3.0, duration * 60.0)
        return Date().addingTimeInterval(secs)
    }

    private var activeMinutes: Double {
        if mode == "until" {
            return max(0.05, min(1440.0, activeEndDate.timeIntervalSinceNow / 60.0))
        }
        return max(0.05, min(1440.0, duration))
    }

    private func formatDuration(_ mins: Double) -> String {
        let totalSec = max(1, Int((mins * 60).rounded()))
        if totalSec < 60 { return "\(totalSec)s" }
        let m = totalSec / 60
        let s = totalSec % 60
        if s == 0 { return ShomerFormat.hm(Double(m)) }
        return "\(m)m \(s)s"
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    PhonePageHeader(title: "Focus", isOpen: snap.state.focus == nil)

                    if let f = snap.state.focus {
                        TimelineView(.periodic(from: .now, by: 1)) { ctx in
                            let leftMs = max(0, f.end - ctx.date.timeIntervalSince1970 * 1000)
                            let pct = f.minutes > 0 ? leftMs / (f.minutes * 60_000) : 0
                            VStack(spacing: 14) {
                                ZStack {
                                    ShomerRing(progress: pct, lineWidth: 16)
                                        .frame(width: 210, height: 210)
                                    VStack(spacing: 4) {
                                        Text(ShomerFormat.clock(leftMs))
                                            .font(.system(size: 38, weight: .bold))
                                            .monospacedDigit()
                                        Text("until \(ShomerFormat.timeOf(f.end))")
                                            .font(.subheadline)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Text("\(snap.state.limits.count) limits blocked on \(snap.config.deviceName)")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(24)
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                        }

                        Button(snap.config.commitment.level == "off" ? "End Focus" : "End early") {
                            Task { await store.act(.focusEnd(), ok: "Focus ended") }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                        .frame(maxWidth: .infinity)
                    } else {
                        Text("Blocks every limited site on \(snap.config.deviceName) right away.")
                            .font(.subheadline).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        Picker("", selection: $mode) {
                            Text("Duration").tag("duration")
                            Text("Until time").tag("until")
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)

                        if mode == "duration" {
                            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                                ForEach([25.0, 60.0, 120.0, 240.0], id: \.self) { m in
                                    Button {
                                        customFieldFocused = false
                                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                        duration = m
                                        customText = "\(Int(m))"
                                    } label: {
                                        Text(ShomerFormat.hm(m))
                                            .font(.headline)
                                            .frame(maxWidth: .infinity)
                                            .frame(height: 52)
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .tint(abs(duration - m) < 0.01 ? ShomerColors.accent : Color.secondary.opacity(0.25))
                                    .foregroundStyle(abs(duration - m) < 0.01 ? .white : .primary)
                                }
                            }

                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Custom minutes").font(.subheadline)
                                    Text("Use decimal for seconds (0.5 = 30s)")
                                        .font(.caption2).foregroundStyle(.secondary)
                                }
                                Spacer()
                                TextField("Min", text: $customText)
                                    .focused($customFieldFocused)
                                    .keyboardType(.decimalPad)
                                    .multilineTextAlignment(.trailing)
                                    .font(.headline.monospacedDigit())
                                    .frame(width: 72)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                                    .onChange(of: customText) { _, val in
                                        let normalized = val.replacingOccurrences(of: ",", with: ".")
                                        var seenDot = false
                                        let filtered = normalized.filter { ch in
                                            if ch.isNumber { return true }
                                            if ch == "." && !seenDot { seenDot = true; return true }
                                            return false
                                        }
                                        if filtered != val { customText = filtered }
                                        if let n = Double(filtered), n >= 0.05, n <= 1440 {
                                            duration = n
                                        }
                                    }
                                Stepper("", value: Binding(
                                    get: { max(1, Int(duration.rounded())) },
                                    set: {
                                        customFieldFocused = false
                                        duration = Double($0)
                                        customText = "\($0)"
                                    }
                                ), in: 1...720, step: 1)
                                .labelsHidden()
                            }
                            .padding(14)
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        } else {
                            VStack(spacing: 10) {
                                DatePicker("Focus until", selection: $targetDate, displayedComponents: .hourAndMinute)
                                    .font(.headline)
                                HStack(spacing: 8) {
                                    Button("Next hour") {
                                        let cal = Calendar.current
                                        var c = cal.dateComponents([.year, .month, .day, .hour], from: .now)
                                        c.hour = (c.hour ?? 0) + 1
                                        if let d = cal.date(from: c) { targetDate = d }
                                    }
                                    .buttonStyle(.bordered)
                                    Button("9:00 PM") {
                                        if let d = Calendar.current.date(bySettingHour: 21, minute: 0, second: 0, of: .now) { targetDate = d }
                                    }
                                    .buttonStyle(.bordered)
                                    Button("11:00 PM") {
                                        if let d = Calendar.current.date(bySettingHour: 23, minute: 0, second: 0, of: .now) { targetDate = d }
                                    }
                                    .buttonStyle(.bordered)
                                    Spacer()
                                }
                            }
                            .padding(16)
                            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }

                        HStack {
                            Text("Ends").foregroundStyle(.secondary)
                            Spacer()
                            let endMs = activeEndDate.timeIntervalSince1970 * 1000
                            Text("\(ShomerFormat.untilText(endMs)) · \(formatDuration(activeMinutes))")
                                .font(.headline)
                                .monospacedDigit()
                        }
                        .padding(16)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                        Button {
                            customFieldFocused = false
                            let untilMs = mode == "until" ? activeEndDate.timeIntervalSince1970 * 1000 : nil
                            let mins = activeMinutes
                            Task { await store.act(.focusStart(minutes: mins, untilMs: untilMs), ok: "Focus started") }
                        } label: {
                            Text("Start Focus")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .frame(height: 44)
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 16)
            }
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { customFieldFocused = false }
                }
            }
            .shomerPhonePage()
            .refreshable { await store.refresh() }
        }
    }
}
