import Foundation

/// The live timer ("time yourself"): how much of the limit in front of you is used, ticking every second.
///
/// The service reports usage every few seconds, and Shomer's own count on the Mac lags up to a minute behind
/// (it writes usage every 30 s). So between reports the timer counts on its own while the service says the time is
/// counting, never goes backwards, and catches up when the service's number gets ahead.
public struct LiveTimerReading: Equatable, Sendable {
    public let id: String
    public let name: String
    public let group: String
    public let kind: String
    public let usedSec: Double
    public let allowedSec: Double
    public let counting: Bool
    public let status: String
    public let sittingSec: Double
    public let entertainmentSec: Double
    public let multiplier: Double

    public var leftSec: Double { max(0, allowedSec - usedSec) }
    public var fraction: Double { allowedSec > 0 ? min(1, usedSec / allowedSec) : 0 }
    /// Five minutes or less left.
    public var isLow: Bool { leftSec <= 300 }

    /// "36:12 / 1h": time used ticking like a stopwatch, the limit in plain units so the two never read alike.
    public var compactText: String { "\(ShomerFormat.stopwatch(usedSec)) / \(ShomerFormat.limitShort(allowedSec))" }
}

@MainActor
public final class LiveTimerTracker {
    private var session: LiveSession?
    private var anchor = Date()
    private var shownUsed: Double = 0
    private var entShown: Double = 0
    private var counting = false
    private var entCounting = false

    public init() {}

    public var isActive: Bool { session != nil }

    /// Feed every new snapshot. Returns true when the timer appeared, disappeared or switched limits.
    @discardableResult
    public func ingest(_ snap: ShomerSnapshot?, at now: Date = Date()) -> Bool {
        let prevUsed = current(at: now)?.usedSec ?? 0
        let prevEnt = entertainment(at: now)
        let next = snap?.live?.session
        let switched = next?.id != session?.id || next?.sub != session?.sub
        if let next { shownUsed = switched ? next.usedSec : max(prevUsed, next.usedSec) }
        let ent = snap?.entertainment?.usedSec ?? 0
        // never backwards, unless the service's total dropped a lot: a new day started
        entShown = ent + 120 < prevEnt ? ent : max(prevEnt, ent)
        session = next
        counting = next?.counting ?? false
        entCounting = snap?.entertainment?.counting ?? counting
        anchor = now
        return switched
    }

    public func current(at now: Date = Date()) -> LiveTimerReading? {
        guard let s = session else { return nil }
        let dt = max(0, now.timeIntervalSince(anchor))
        let used = min(s.allowedSec, shownUsed + (counting ? dt : 0))
        let ent = entShown + (entCounting ? dt : 0)
        let sitting = s.sittingStart.map { max(0, now.timeIntervalSince1970 - $0 / 1000) } ?? 0
        return LiveTimerReading(id: s.id, name: s.name, group: s.group, kind: s.kind, usedSec: used, allowedSec: s.allowedSec,
                                counting: counting, status: s.status, sittingSec: sitting, entertainmentSec: ent, multiplier: s.multiplier ?? 1)
    }

    /// Today's entertainment total even when no limit is in front of you.
    public func entertainment(at now: Date = Date()) -> Double {
        entShown + (entCounting ? max(0, now.timeIntervalSince(anchor)) : 0)
    }
}

public extension ShomerFormat {
    /// 36:12, 1:05:09.
    static func stopwatch(_ sec: Double) -> String {
        let t = max(0, Int(sec))
        let h = t / 3600, m = (t % 3600) / 60, s = t % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    /// 1h, 45m, 1h 30m.
    static func limitShort(_ sec: Double) -> String { hm(sec / 60) }
}
