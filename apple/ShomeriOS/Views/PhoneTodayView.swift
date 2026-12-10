import SwiftUI

struct PhoneTodayView: View {
    @Environment(PhoneStore.self) private var store
    let snap: ShomerSnapshot
    @State private var expandedId: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    PhonePageHeader(title: "Today", isOpen: snap.state.focus == nil, counting: snap.live?.counting == true)

                    ForEach(store.sentItems) { item in
                        HStack(spacing: 10) {
                            ProgressView()
                            VStack(alignment: .leading) {
                                Text(item.what).font(.subheadline.weight(.semibold))
                                Text("Waiting for \(snap.config.deviceName)…")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                        .padding(14)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }

                    ForEach(snap.pending) { p in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(p.summary).font(.subheadline.weight(.semibold))
                                Text("Waits until \(ShomerFormat.untilText(p.applyAt))")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Cancel") {
                                Task { await store.act(.pendingCancel(id: p.id), ok: "Cancelled") }
                            }
                            .buttonStyle(.bordered)
                        }
                        .padding(14)
                        .background(ShomerColors.warn.opacity(0.12), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }

                    if let f = snap.state.focus {
                        HStack(spacing: 12) {
                            Image(systemName: "scope").font(.title3).foregroundStyle(ShomerColors.accent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Focus").font(.headline)
                                Text("Until \(ShomerFormat.timeOf(f.end))").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                                Text(ShomerFormat.clock(f.end - ctx.date.timeIntervalSince1970 * 1000))
                                    .font(.headline.monospacedDigit())
                            }
                        }
                        .padding(16)
                        .background(ShomerColors.accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }

                    summaryRing

                    if snap.state.limits.isEmpty {
                        VStack(spacing: 8) {
                            Text("No limits yet").font(.headline)
                            Text("Add one in Limits.").font(.caption).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(28)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    } else {
                        ForEach(snap.state.limits) { lim in
                            limitCard(lim)
                        }
                    }

                    syncFooter
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 16)
            }
            .shomerPhonePage()
            .refreshable { await store.refresh() }
        }
    }

    private var summaryRing: some View {
        let applying = snap.state.limits.filter(\.applies)
        let total = applying.reduce(0.0) { $0 + $1.allowedSec / 60 }
        let used = applying.reduce(0.0) { $0 + min($1.usedSec, $1.allowedSec) / 60 }
        let pct = total > 0 ? used / total : 0

        return HStack(spacing: 16) {
            ShomerRing(progress: pct, lineWidth: 11)
                .frame(width: 86, height: 86)
            VStack(alignment: .leading, spacing: 3) {
                Text("Used on \(snap.config.deviceName)")
                    .font(.caption).foregroundStyle(.secondary)
                Text(ShomerFormat.hm(used))
                    .font(.title.bold()).monospacedDigit()
                Text("of \(ShomerFormat.hm(total)) · resets \(ShomerFormat.timeOf(snap.state.nextReset))")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(18)
        .shomerGlass(cornerRadius: 20)
    }

    private func limitCard(_ lim: LimitStatus) -> some View {
        let isOpen = expandedId == lim.id
        let wk = Array((snap.history[lim.id] ?? []).suffix(7))
        let mx = max(lim.minutes, wk.max() ?? 1, 1)

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                SiteIconView(domain: lim.sites.first ?? "", url: store.iconURL(for: lim.sites.first ?? ""), size: 28)
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(lim.name).font(.headline)
                        Spacer()
                        LimitChip(limit: lim, nextReset: snap.state.nextReset)
                    }
                    ProgressView(value: lim.allowedSec > 0 ? min(1, lim.usedSec / lim.allowedSec) : 0)
                        .tint(ShomerColors.barColor(status: lim.status))
                }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                withAnimation(.shomer) {
                    expandedId = isOpen ? nil : lim.id
                }
            }

            if let subs = lim.sublimits, !subs.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(subs) { s in
                            HStack(spacing: 4) {
                                SiteIconView(domain: s.domain, url: store.iconURL(for: s.domain), size: 14)
                                Text("\(ShomerFormat.siteName(s.domain)) \(ShomerFormat.hm(min(s.usedSec, s.allowedSec) / 60))/\(ShomerFormat.hm(Double(s.minutes)))")
                                    .font(.caption2.weight(.medium)).monospacedDigit()
                            }
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(s.status == "off" ? ShomerColors.warn.opacity(0.16) : Color.primary.opacity(0.06), in: Capsule())
                        }
                        if let p = lim.pacing, p.enabled {
                            PacingPill(pacing: p)
                        }
                    }
                }
            } else if let p = lim.pacing, p.enabled {
                PacingPill(pacing: p)
            }

            if isOpen {
                VStack(alignment: .leading, spacing: 10) {
                    Text("\(ShomerFormat.hm(min(lim.usedSec, lim.allowedSec) / 60)) of \(ShomerFormat.hm(lim.allowedSec / 60)) today · resets \(ShomerFormat.timeOf(snap.state.nextReset))")
                        .font(.caption).foregroundStyle(.secondary)

                    HStack(alignment: .bottom, spacing: 6) {
                        ForEach(wk.indices, id: \.self) { i in
                            let m = wk[i]
                            VStack(spacing: 3) {
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(i == wk.count - 1 ? ShomerColors.accent : (m > lim.minutes ? ShomerColors.warn : ShomerColors.accent.opacity(0.35)))
                                    .frame(height: max(4, CGFloat(m) / CGFloat(mx) * 44))
                                Text(ShomerFormat.hm(Double(m)))
                                    .font(.system(size: 9)).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }

                    HStack(spacing: 8) {
                        Button("15 min less") {
                            let next = max(15, lim.minutes - 15)
                            Task { await store.act(.limitUpdate(id: lim.id, minutes: next), ok: "\(lim.name): \(ShomerFormat.hm(Double(next))) a day") }
                        }
                        .buttonStyle(.bordered)
                        .frame(maxWidth: .infinity)
                        .disabled(lim.minutes <= 15)

                        Button("+15 min today") {
                            Task { await store.act(.limitExtend(id: lim.id, minutes: 15), ok: "15 more minutes today") }
                        }
                        .buttonStyle(.bordered)
                        .frame(maxWidth: .infinity)
                    }
                }
                .padding(.top, 4)
            }
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var syncFooter: some View {
        HStack(spacing: 6) {
            Circle().fill(store.errorText != nil ? ShomerColors.warn : ShomerColors.ok).frame(width: 7, height: 7)
            if let err = store.errorText {
                Text(err).font(.caption).foregroundStyle(.secondary)
            } else {
                Text("\(snap.config.deviceName) · \(store.via?.rawValue ?? "Synced")")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
    }
}
