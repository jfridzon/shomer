import Foundation
import UserNotifications

private final class NotifierDelegate: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }
}

/// Delivers native, deduplicated macOS and iOS alerts only on meaningful state transitions
/// (Focus start/end, daily limits, sub-limits, session breaks, running low, quiet hours).
@MainActor
public final class ShomerNotifier {
    public static let shared = ShomerNotifier()

    private let delegate = NotifierDelegate()
    private var seeded = false
    private var requestedAuth = false
    private var prevFocusEnd: Double?
    private var prevQuietOn = false
    private var prevLimits: [String: String] = [:]
    private var prevSublimits: [String: String] = [:]
    private var sentKeys: [String: Date] = [:]
    private var prefsReadAt = Date.distantPast
    private var cachedPrefs = UserPreferences()
    private var goalNotifiedDay: String?

    private init() {
        UNUserNotificationCenter.current().delegate = delegate
    }

    public func requestAuthorization() {
        guard !requestedAuth else { return }
        requestedAuth = true
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    public func process(snapshot snap: ShomerSnapshot) {
        let now = Date()
        let focus = snap.state.focus
        let focusEnd = focus?.end
        let quietOn = snap.state.quiet != nil

        if !seeded {
            seeded = true
            prevFocusEnd = focusEnd
            prevQuietOn = quietOn
            for l in snap.state.limits {
                prevLimits[l.id] = l.status
                for s in l.sublimits ?? [] {
                    prevSublimits["\(l.id):\(s.domain)"] = s.status
                }
            }
            #if os(iOS)
            syncFocusEndSchedule(focus: focus)
            #endif
            return
        }

        requestAuthorization()

        if let end = focusEnd, prevFocusEnd == nil {
            send(
                key: "focus:on:\(Int(end / 1000))",
                title: "Focus is on",
                body: "Limited sites blocked until \(ShomerFormat.timeOf(end)).",
                cooldown: 10
            )
        } else if focusEnd == nil, prevFocusEnd != nil {
            send(
                key: "focus:off:\(Int(now.timeIntervalSince1970 / 15))",
                title: "Focus finished",
                body: "Limited sites are back to their regular schedule.",
                cooldown: 10
            )
        }
        prevFocusEnd = focusEnd

        #if os(iOS)
        syncFocusEndSchedule(focus: focus)
        #endif

        if quietOn && !prevQuietOn {
            send(
                key: "quiet:on:\(snap.state.day)",
                title: "Quiet hours started",
                body: snap.state.quiet.map { "Limited sites blocked until \(ShomerFormat.timeOf($0.until))." } ?? "Limited sites blocked until morning.",
                cooldown: 3600
            )
        }
        prevQuietOn = quietOn

        #if os(macOS)
        nudge(snap, now: now)
        #endif

        for l in snap.state.limits {
            let old = prevLimits[l.id]
            prevLimits[l.id] = l.status
            if let old, old != l.status {
                if l.status == "off" && (old == "ok" || old == "low" || old == "cooldown") {
                    send(
                        key: "lim:off:\(l.id):\(snap.state.day)",
                        title: "\(l.name) reached its limit",
                        body: "Blocked until \(ShomerFormat.timeOf(snap.state.nextReset)).",
                        cooldown: 300
                    )
                } else if l.status == "cooldown" {
                    let brk = l.pacing?.breakMinutes ?? 10
                    send(
                        key: "lim:brk:\(l.id)",
                        title: "\(l.name) paused",
                        body: "\(brk)m continuous-session break to reset your pace.",
                        cooldown: 180
                    )
                } else if l.status == "low" && old == "ok" {
                    let leftM = max(1, Int(ceil(l.leftSec / 60)))
                    send(
                        key: "lim:low:\(l.id):\(snap.state.day)",
                        title: "\(l.name) running low",
                        body: "\(leftM) \(leftM == 1 ? "minute" : "minutes") left today.",
                        cooldown: 300
                    )
                }
            }

            for s in l.sublimits ?? [] {
                let key = "\(l.id):\(s.domain)"
                let oldSub = prevSublimits[key]
                prevSublimits[key] = s.status
                if let oldSub, oldSub != s.status, s.status == "off" {
                    send(
                        key: "sub:off:\(key):\(snap.state.day)",
                        title: "\(ShomerFormat.siteName(s.domain)) hit its cap",
                        body: "Blocked for today inside \(l.name).",
                        cooldown: 300
                    )
                }
            }
        }
    }

    /// The phone or Mac preferences, re-read from disk at most every 15 seconds (another process may change them).
    var prefs: UserPreferences {
        let now = Date()
        if now.timeIntervalSince(prefsReadAt) > 15 {
            prefsReadAt = now
            cachedPrefs = ShomerAppGroup.read(UserPreferences.self, filename: "preferences.json") ?? UserPreferences()
        }
        return cachedPrefs
    }

    /// The sitting reminder ("20 minutes straight on YouTube") and the daily goal, both on the Mac where the time
    /// is spent: the iPhone only hears from the Mac while its app is open.
    private func nudge(_ snap: ShomerSnapshot, now: Date) {
        let p = prefs
        if let s = snap.live?.session, s.counting, let start = s.sittingStart, p.nudgeEvery > 0 {
            let mins = Int((now.timeIntervalSince1970 - start / 1000) / 60)
            let step = mins / p.nudgeEvery
            if step >= 1 {
                let left = max(0, s.allowedSec - s.usedSec)
                send(
                    key: "sit:\(s.id):\(Int(start / 1000)):\(step)",
                    title: "\(ShomerFormat.hm(Double(step * p.nudgeEvery))) straight on \(s.name)",
                    body: left > 0 ? "\(ShomerFormat.hm(left / 60)) left today. Good moment for a break?" : "Good moment for a break?",
                    cooldown: 600
                )
            }
        }
        if let goal = p.goal, let ent = snap.entertainment, ent.usedSec >= Double(goal * 60), goalNotifiedDay != snap.state.day {
            goalNotifiedDay = snap.state.day
            // only when it is crossed while Shomer watches, not on launch after the fact
            if ent.counting {
                send(key: "goal:\(snap.state.day)", title: "Daily goal reached",
                     body: "\(ShomerFormat.hm(ent.usedSec / 60)) of entertainment today, your goal was \(ShomerFormat.hm(Double(goal))).", cooldown: 3600)
            }
        }
    }

    #if os(iOS)
    private func syncFocusEndSchedule(focus: FocusSession?) {
        let id = "shomer.focus.done"
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [id])
        guard let focus else { return }
        let sec = focus.end / 1000.0 - Date().timeIntervalSince1970
        guard sec > 2 else { return }
        let content = UNMutableNotificationContent()
        content.title = "Focus finished"
        content.body = "Limited sites on your Mac are unlocked."
        content.sound = .default
        let req = UNNotificationRequest(
            identifier: id,
            content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: sec, repeats: false)
        )
        center.add(req)
    }
    #endif

    private func send(key: String, title: String, body: String, cooldown: TimeInterval) {
        let now = Date()
        if let prev = sentKeys[key], now.timeIntervalSince(prev) < cooldown { return }
        sentKeys[key] = now
        if sentKeys.count > 120 {
            sentKeys = sentKeys.filter { now.timeIntervalSince($0.value) < 7200 }
        }

        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let req = UNNotificationRequest(
            identifier: "shomer.\(key).\(Int(now.timeIntervalSince1970))",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(req)
    }
}
