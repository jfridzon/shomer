import SwiftUI

struct PhoneTodayView: View {
    @Environment(PhoneStore.self) private var store
    let snap: ShomerSnapshot
    @State private var expandedId: String?
    @State private var editing: LimitConfig?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    banners

                    LiveNowCard(snap: snap, tracker: store.live, compact: true) { store.iconURL(for: $0) }
                        .padding(16)
                        .shomerGlass(cornerRadius: 22)

                    EntertainmentTodayCard(snap: snap, tracker: store.live, goal: store.prefs.goal, compact: true)
                        .padding(16)
                        .shomerGlass(cornerRadius: 22)

                    limitsSection

                    Text("\(snap.config.deviceName) · \(store.connectionText)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.top, 6)
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .shomerPage("Today")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    InteractiveShomerMark(style: store.prefs.animStyle, sound: store.prefs.soundStyle, size: 30, startOpen: snap.state.focus == nil)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    PhoneConnectionPill()
                }
            }
            .refreshable { await store.refresh() }
            .sheet(item: $editing) { lim in
                PhoneLimitEditorSheet(snap: snap, limit: lim)
            }
        }
    }

    // MARK: - Banners: Focus, quiet hours, changes on their way

    @ViewBuilder
    private var banners: some View {
        if let f = snap.state.focus {
            Button {
                store.tab = "focus"
            } label: {
                banner(icon: "scope", tint: ShomerColors.accent, title: "Focus is on",
                       text: "Every limited site is blocked until \(ShomerFormat.timeOf(f.end)).") {
                    TimelineView(.periodic(from: .now, by: 1)) { ctx in
                        Text(ShomerFormat.clock(f.end - ctx.date.timeIntervalSince1970 * 1000))
                            .font(.headline.monospacedDigit())
                    }
                }
            }
            .buttonStyle(.plain)
        } else if let q = snap.state.quiet {
            banner(icon: "moon.fill", tint: ShomerColors.accent, title: "Quiet hours",
                   text: "Every limited site is blocked until \(ShomerFormat.timeOf(q.until)).") { EmptyView() }
        }

        ForEach(store.sentItems) { item in
            banner(icon: "paperplane.fill", tint: ShomerColors.accent, title: item.what,
                   text: "On its way to \(snap.config.deviceName) through GitHub. It applies within a minute.") {
                ProgressView()
            }
        }

        ForEach(snap.pending) { p in
            banner(icon: "clock.fill", tint: ShomerColors.warn, title: p.summary,
                   text: p.ready == true ? "Ready. Apply it on \(snap.config.deviceName) with the password." : "Waits until \(ShomerFormat.untilText(p.applyAt)).") {
                Button("Cancel") {
                    Task { await store.act(.pendingCancel(id: p.id), ok: "Cancelled") }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
    }

    private func banner<Trailing: View>(icon: String, tint: Color, title: String, text: String, @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(tint)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            trailing()
        }
        .padding(14)
        .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    // MARK: - Limits

    @ViewBuilder
    private var limitsSection: some View {
        PhoneSectionTitle("Limits", trailing: snap.state.limits.isEmpty ? nil : "Tap one for more")
        if snap.state.limits.isEmpty {
            VStack(spacing: 10) {
                Image(systemName: "timer").font(.largeTitle).foregroundStyle(ShomerColors.accent)
                Text("No limits yet").font(.headline)
                Text("Give a site a daily budget and Shomer keeps count on \(snap.config.deviceName).")
                    .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                Button("Add a limit") { store.tab = "limits" }
                    .buttonStyle(.borderedProminent)
            }
            .frame(maxWidth: .infinity)
            .padding(24)
            .shomerGlass(cornerRadius: 22)
        } else {
            VStack(spacing: 10) {
                ForEach(snap.state.limits) { lim in
                    limitCard(lim)
                }
            }
        }
    }

    private func limitCard(_ lim: LimitStatus) -> some View {
        let isOpen = expandedId == lim.id
        let counting = snap.live?.session?.id == lim.id && snap.live?.counting == true
        let cfg = snap.config.limits.first { $0.id == lim.id }

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                SiteIconView(domain: lim.sites.first ?? "", url: store.iconURL(for: lim.sites.first ?? ""), size: 30)
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Text(lim.name).font(.headline).lineLimit(1)
                        if counting {
                            Circle().fill(ShomerColors.ok).frame(width: 7, height: 7)
                                .accessibilityLabel("Counting now")
                        }
                        if cfg?.isTrial == true { TrialBadge() }
                        Spacer(minLength: 4)
                        LimitChip(limit: lim, nextReset: snap.state.nextReset)
                    }
                    ProgressView(value: lim.allowedSec > 0 ? min(1, lim.usedSec / lim.allowedSec) : 0)
                        .tint(ShomerColors.barColor(status: lim.status))
                }
            }

            if let subs = lim.sublimits, !subs.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(subs) { s in
                            HStack(spacing: 4) {
                                SiteIconView(domain: s.domain, url: store.iconURL(for: s.domain), size: 14)
                                Text("\(ShomerFormat.siteName(s.domain)) \(ShomerFormat.hm(min(s.usedSec, s.allowedSec) / 60)) of \(ShomerFormat.hm(Double(s.minutes)))")
                                    .font(.caption2.weight(.medium)).monospacedDigit()
                            }
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(s.status == "off" ? ShomerColors.warn.opacity(0.16) : Color.primary.opacity(0.06), in: Capsule())
                        }
                    }
                }
            }

            if isOpen {
                expanded(lim, cfg: cfg)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(16)
        .shomerGlass(cornerRadius: 22, interactive: true)
        .contentShape(RoundedRectangle(cornerRadius: 22))
        .onTapGesture {
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
            withAnimation(.shomer) { expandedId = isOpen ? nil : lim.id }
        }
    }

    private func expanded(_ lim: LimitStatus, cfg: LimitConfig?) -> some View {
        let wk = Array((snap.history[lim.id] ?? []).suffix(7))
        let mx = max(lim.minutes, wk.max() ?? 1, 1)
        let canMore = store.canLoosen(limitId: lim.id)

        return VStack(alignment: .leading, spacing: 12) {
            Text("\(ShomerFormat.hm(min(lim.usedSec, lim.allowedSec) / 60)) of \(ShomerFormat.hm(lim.allowedSec / 60)) used today. Refills at \(ShomerFormat.timeOf(snap.state.nextReset)).")
                .font(.caption).foregroundStyle(.secondary)

            if !wk.isEmpty {
                HStack(alignment: .bottom, spacing: 6) {
                    ForEach(wk.indices, id: \.self) { i in
                        let m = wk[i]
                        VStack(spacing: 3) {
                            RoundedRectangle(cornerRadius: 3)
                                .fill(i == wk.count - 1 ? ShomerColors.accent : (m > lim.minutes ? ShomerColors.warn : ShomerColors.accent.opacity(0.35)))
                                .frame(height: max(4, CGFloat(m) / CGFloat(mx) * 44))
                            Text(dayLetter(wk.count - 1 - i))
                                .font(.system(size: 9, weight: i == wk.count - 1 ? .bold : .regular))
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .frame(height: 60, alignment: .bottom)
                .accessibilityLabel("Last 7 days")
            }

            HStack(spacing: 10) {
                if canMore {
                    Button {
                        Task { await store.act(.limitExtend(id: lim.id, minutes: 15), ok: "15 more minutes today") }
                    } label: {
                        Label("15 min today", systemImage: "plus")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
                if let cfg {
                    Button {
                        editing = cfg
                    } label: {
                        Label("Change limit", systemImage: "slider.horizontal.3")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
            }
            .controlSize(.large)

            if !canMore {
                Label("More time today needs the password on \(snap.config.deviceName).", systemImage: "lock.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.top, 2)
    }

    private func dayLetter(_ daysAgo: Int) -> String {
        let d = Date(timeIntervalSince1970: snap.now / 1000.0 - Double(daysAgo) * 86400)
        return daysAgo == 0 ? "Today" : d.formatted(.dateTime.weekday(.narrow))
    }
}
