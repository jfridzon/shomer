import Foundation

// MARK: - Pacing & Sub-limits

public enum PacingZone: String, Codable, Sendable {
    case green, amber, red
}

public struct PacingConfig: Codable, Equatable, Sendable {
    public var enabled: Bool
    public var graceMinutes: Int
    public var rampMinutes: Int
    public var maxMultiplier: Double
    public var cooldownMinutes: Int
    public var breakMinutes: Int

    public init(
        enabled: Bool = false,
        graceMinutes: Int = 15,
        rampMinutes: Int = 20,
        maxMultiplier: Double = 2.5,
        cooldownMinutes: Int = 10,
        breakMinutes: Int = 0
    ) {
        self.enabled = enabled
        self.graceMinutes = graceMinutes
        self.rampMinutes = rampMinutes
        self.maxMultiplier = maxMultiplier
        self.cooldownMinutes = cooldownMinutes
        self.breakMinutes = breakMinutes
    }

    public static let off = PacingConfig(enabled: false, graceMinutes: 15, rampMinutes: 20, maxMultiplier: 2.5, cooldownMinutes: 10, breakMinutes: 0)
    public static let gentle = PacingConfig(enabled: true, graceMinutes: 20, rampMinutes: 25, maxMultiplier: 1.75, cooldownMinutes: 10, breakMinutes: 0)
    public static let balanced = PacingConfig(enabled: true, graceMinutes: 15, rampMinutes: 20, maxMultiplier: 2.5, cooldownMinutes: 10, breakMinutes: 0)
    public static let strict = PacingConfig(enabled: true, graceMinutes: 10, rampMinutes: 15, maxMultiplier: 3.0, cooldownMinutes: 15, breakMinutes: 10)
}

public struct PacingRuntime: Codable, Equatable, Sendable {
    public var enabled: Bool
    public var graceMinutes: Int
    public var rampMinutes: Int
    public var maxMultiplier: Double
    public var cooldownMinutes: Int
    public var breakMinutes: Int
    public var sessionSec: Int
    public var multiplier: Double
    public var zone: PacingZone
    public var cooldownUntil: Double?

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = (try? c.decode(Bool.self, forKey: .enabled)) ?? false
        graceMinutes = (try? c.decode(Int.self, forKey: .graceMinutes)) ?? 15
        rampMinutes = (try? c.decode(Int.self, forKey: .rampMinutes)) ?? 20
        maxMultiplier = (try? c.decode(Double.self, forKey: .maxMultiplier)) ?? 2.5
        cooldownMinutes = (try? c.decode(Int.self, forKey: .cooldownMinutes)) ?? 10
        breakMinutes = (try? c.decode(Int.self, forKey: .breakMinutes)) ?? 0
        sessionSec = (try? c.decode(Int.self, forKey: .sessionSec)) ?? 0
        multiplier = (try? c.decode(Double.self, forKey: .multiplier)) ?? 1.0
        zone = (try? c.decode(PacingZone.self, forKey: .zone)) ?? .green
        cooldownUntil = try? c.decode(Double.self, forKey: .cooldownUntil)
    }

    public init(enabled: Bool = false, graceMinutes: Int = 15, rampMinutes: Int = 20, maxMultiplier: Double = 2.5, cooldownMinutes: Int = 10, breakMinutes: Int = 0, sessionSec: Int = 0, multiplier: Double = 1.0, zone: PacingZone = .green, cooldownUntil: Double? = nil) {
        self.enabled = enabled
        self.graceMinutes = graceMinutes
        self.rampMinutes = rampMinutes
        self.maxMultiplier = maxMultiplier
        self.cooldownMinutes = cooldownMinutes
        self.breakMinutes = breakMinutes
        self.sessionSec = sessionSec
        self.multiplier = multiplier
        self.zone = zone
        self.cooldownUntil = cooldownUntil
    }

    public var asConfig: PacingConfig {
        PacingConfig(enabled: enabled, graceMinutes: graceMinutes, rampMinutes: rampMinutes, maxMultiplier: maxMultiplier, cooldownMinutes: cooldownMinutes, breakMinutes: breakMinutes)
    }
}

public struct SublimitStatus: Codable, Equatable, Identifiable, Sendable {
    public var id: String { domain }
    public let domain: String
    public let minutes: Int
    public let allowedSec: Double
    public let usedSec: Double
    public let leftSec: Double
    public let status: String
}

// MARK: - Snapshot & Config

public struct ShomerSnapshot: Codable, Equatable, Sendable {
    public let version: String
    public let now: Double
    public let platform: String
    public let config: PublicConfig
    public let state: RuntimeState
    public let days: [String]
    public let history: [String: [Int]]
    public let siteHistory: [String: [Int]]?
    public let heat: [[Int]]?
    public let top: [TopSite]
    public let events: [ShomerEvent]
    public let pending: [PendingChange]
    public let live: LiveSample?
    public let agent: AgentStatus
    public let uninstallAllowed: Bool?
    public let managed: ManagedInfo?
    public let results: [CommandResult]?
    public let iconSigs: [String: String]?
    public let icons: [String: String]?
    public var entertainment: EntertainmentToday? = nil

    public func isManagedOff(_ key: String) -> Bool {
        managed?.off.contains(key) ?? false
    }
}

public struct PublicConfig: Codable, Equatable, Sendable {
    public let setupDone: Bool
    public let deviceName: String
    public let resetHour: Int
    public let limits: [LimitConfig]
    public let blocked: [BlockedRule]
    public let quiet: QuietConfig
    public let adult: AdultConfig
    public let privateWindows: Bool
    public let commitment: CommitmentPublic
    public let focus: FocusSession?
    public let sync: SyncPublic
    public let phones: [PairedPhone]

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        setupDone = (try? c.decode(Bool.self, forKey: .setupDone)) ?? true
        deviceName = (try? c.decode(String.self, forKey: .deviceName)) ?? "This computer"
        resetHour = (try? c.decode(Int.self, forKey: .resetHour)) ?? 4
        limits = (try? c.decode([LimitConfig].self, forKey: .limits)) ?? []
        blocked = (try? c.decode([BlockedRule].self, forKey: .blocked)) ?? []
        quiet = (try? c.decode(QuietConfig.self, forKey: .quiet)) ?? QuietConfig(on: false, from: "23:00", to: "04:00")
        adult = (try? c.decode(AdultConfig.self, forKey: .adult)) ?? AdultConfig(on: true)
        privateWindows = (try? c.decode(Bool.self, forKey: .privateWindows)) ?? false
        commitment = (try? c.decode(CommitmentPublic.self, forKey: .commitment)) ?? .default
        focus = try? c.decode(FocusSession.self, forKey: .focus)
        sync = (try? c.decode(SyncPublic.self, forKey: .sync)) ?? SyncPublic(lan: false, github: nil, paired: false)
        phones = (try? c.decode([PairedPhone].self, forKey: .phones)) ?? []
    }
}

public struct LimitConfig: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let sites: [String]
    public let minutes: Int
    public let days: [Int]
    public let sublimits: [String: Int]?
    public let pacing: PacingConfig?
    /// "app" for a limit on a Mac app (Stremio); nil for websites.
    public var kind: String? = nil
    /// An app limit on trial: changing it never asks for the password.
    public var trial: Bool? = nil

    public var isApp: Bool { kind == "app" }
    public var isTrial: Bool { trial == true }
}

public struct BlockedRule: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let domain: String
    public let on: Bool
    public let window: TimeWindow?
}

public struct TimeWindow: Codable, Equatable, Sendable {
    public var days: [Int]
    public var from: String
    public var to: String

    public init(days: [Int], from: String, to: String) {
        self.days = days
        self.from = from
        self.to = to
    }
}

public struct QuietConfig: Codable, Equatable, Sendable {
    public var on: Bool
    public var from: String
    public var to: String
}

public struct AdultConfig: Codable, Equatable, Sendable {
    public let on: Bool
}

public struct CommitmentPublic: Codable, Equatable, Sendable {
    public let level: String
    public let hasPassword: Bool
    public let hasGuardian: Bool
    public let salts: SecretPairs
    public let iter: IterPairs

    public static let `default` = CommitmentPublic(
        level: "off", hasPassword: false, hasGuardian: false,
        salts: SecretPairs(password: nil, guardian: nil),
        iter: IterPairs(password: nil, guardian: nil)
    )
}

public struct SecretPairs: Codable, Equatable, Sendable {
    public let password: String?
    public let guardian: String?
}

public struct IterPairs: Codable, Equatable, Sendable {
    public let password: Int?
    public let guardian: Int?
}

public struct FocusSession: Codable, Equatable, Sendable {
    public let start: Double
    public let end: Double
    public let minutes: Double
    public let from: String?
}

public struct SyncPublic: Codable, Equatable, Sendable {
    public let lan: Bool
    public let github: GitHubRepoRef?
    public let paired: Bool
}

public struct GitHubRepoRef: Codable, Equatable, Sendable {
    public let repo: String
}

public struct PairedPhone: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let pairedAt: Double
    public let lastSeen: Double
}

public struct RuntimeState: Codable, Equatable, Sendable {
    public let day: String
    public let nextReset: Double
    public let focus: FocusSession?
    public let quiet: QuietWindow?
    public let limits: [LimitStatus]
    public let blocked: [ActiveBlock]
}

public struct QuietWindow: Codable, Equatable, Sendable {
    public let until: Double
}

public struct LimitStatus: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let name: String
    public let sites: [String]
    public let minutes: Int
    public let days: [Int]
    public let bonus: Int
    public let allowedSec: Double
    public let usedSec: Double
    public let leftSec: Double
    public let applies: Bool
    public let status: String
    public let sublimits: [SublimitStatus]?
    public let pacing: PacingRuntime?
    public var kind: String? = nil
    public var trial: Bool? = nil
}

public struct ActiveBlock: Codable, Equatable, Sendable {
    public let domain: String
    public let reason: String
    public let until: Double?
    public let label: String?
}

public struct TopSite: Codable, Equatable, Identifiable, Sendable {
    public var id: String { site }
    public let site: String
    public let minutes: Int
}

public struct ShomerEvent: Codable, Equatable, Sendable {
    public let t: Double
    public let kind: String
    public let text: String
    public let host: String?
    public let reason: String?
    public let from: String?
}

public struct PendingChange: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let summary: String
    public let from: String?
    public let applyAt: Double
    public let ready: Bool?
    public let type: String?
}

public struct LiveSample: Codable, Equatable, Sendable {
    public let host: String?
    public let app: String?
    public let limitIds: [String]
    public let counting: Bool
    /// The limit in front of you right now (a site or a Mac app), for the live timer.
    public var session: LiveSession? = nil
}

/// What the live timer shows: time used today of the limit that will cut you off (the tighter of a group and its
/// sub-limit), and whether it is counting right now.
public struct LiveSession: Codable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let group: String
    public let kind: String
    public let site: String?
    public let sub: String?
    public let usedSec: Double
    public let allowedSec: Double
    public let leftSec: Double
    public let status: String
    public let counting: Bool
    public let sittingStart: Double?
    public let multiplier: Double?
}

/// Time today on everything that has a limit (TikTok, Instagram, YouTube, Stremio...), without pacing surcharges.
public struct EntertainmentToday: Codable, Equatable, Sendable {
    public let usedSec: Double
    public let counting: Bool
    /// Minutes per day, aligned with `ShomerSnapshot.days` (oldest first, today last).
    public var history: [Int]? = nil
}

public struct AgentStatus: Codable, Equatable, Sendable {
    public let connected: Bool
}

public struct ManagedInfo: Codable, Equatable, Sendable {
    public let by: String
    public let title: String
    public let short: String
    public let detail: String
    public let limitNote: String?
    public let settingsNote: String?
    public let phone: String?
    public let phoneNote: String?
    public let off: [String]
    public let quiet: ManagedQuiet?
    public let adult: ManagedAdult?
    public let blocked: String?
    public let uninstall: String?
    public let service: String?
}

public struct ManagedQuiet: Codable, Equatable, Sendable {
    public let title: String
    public let text: String
}

public struct ManagedAdult: Codable, Equatable, Sendable {
    public let small: String?
    public let text: String
    public let rows: [[String]]?
}

public struct CommandResult: Codable, Equatable, Sendable {
    public let id: String?
    public let status: String
    public let summary: String?
    public let error: String?
    public let auth: String?
    public let delayMs: Double?
    public let applyAt: Double?
    public let until: Double?
}

// MARK: - Pairing & Preferences

public struct PairingPayload: Codable, Equatable, Sendable {
    public struct GitHubCreds: Codable, Equatable, Sendable {
        public let r: String
        public let t: String
    }
    public let k: String
    public let n: String
    public let p: String?
    public var l: String?
    public var lh: String?
    public var g: GitHubCreds?

    public static func parse(from raw: String) -> PairingPayload? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let b64Token: String
        if let range = trimmed.range(of: "#p=") {
            b64Token = String(trimmed[range.upperBound...])
        } else {
            b64Token = trimmed
        }
        guard let data = ShomerCrypto.unb64url(b64Token),
              let payload = try? JSONDecoder().decode(PairingPayload.self, from: data),
              !payload.k.isEmpty else {
            return nil
        }
        return payload
    }
}

public struct PairingLinkResponse: Codable, Equatable, Sendable {
    public let link: String
    public let lan: String?
    public let relay: Bool
}

public enum LockAnimStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case lift
    case pivot

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .lift: return "Vertical lift"
        case .pivot: return "Mechanical pivot"
        }
    }
}

public enum LockSoundPreset: String, Codable, CaseIterable, Identifiable, Sendable {
    case brass
    case precision
    case vault
    case crisp
    case off

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .brass: return "Brass Padlock"
        case .precision: return "Precision Latch"
        case .vault: return "Heavy Vault"
        case .crisp: return "Crisp Snap"
        case .off: return "Off"
        }
    }
}

public struct UserPreferences: Codable, Equatable, Sendable {
    public var animStyle: LockAnimStyle
    public var soundStyle: LockSoundPreset
    public var phoneName: String
    /// Optional so older preference files still read; nil means on.
    public var liveTimer: Bool?

    public var liveTimerEnabled: Bool {
        get { liveTimer ?? true }
        set { liveTimer = newValue }
    }
    /// Personal daily entertainment goal in minutes, below what the limits allow. Nil or 0: no goal.
    public var goalMinutes: Int?
    /// Remind after this many minutes in one sitting on a limited site (and again every time it passes another
    /// such stretch). Nil means the default, 20; 0 turns it off.
    public var nudgeMinutes: Int?

    public var goal: Int? { (goalMinutes ?? 0) > 0 ? goalMinutes : nil }
    public var nudgeEvery: Int { nudgeMinutes ?? 20 }

    public init(animStyle: LockAnimStyle = .lift, soundStyle: LockSoundPreset = .brass, phoneName: String = "iPhone") {
        self.animStyle = animStyle
        self.soundStyle = soundStyle
        self.phoneName = phoneName
    }
}

// MARK: - Formatting helpers

public enum ShomerFormat {
    public static func hm(_ minutes: Double) -> String {
        let m = max(0, Int(minutes.rounded()))
        let h = m / 60, r = m % 60
        if h > 0 { return r > 0 ? "\(h)h \(r)m" : "\(h)h" }
        return "\(r)m"
    }

    public static func clock(_ ms: Double) -> String {
        let total = max(0, Int(ceil(ms / 1000.0)))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%d:%02d", m, s)
    }

    public static func timeOf(_ ms: Double) -> String {
        let d = Date(timeIntervalSince1970: ms / 1000.0)
        return DateFormatter.localizedString(from: d, dateStyle: .none, timeStyle: .short)
    }

    public static func untilText(_ ms: Double, now: Double = Date().timeIntervalSince1970 * 1000) -> String {
        let d = Date(timeIntervalSince1970: ms / 1000.0)
        let n = Date(timeIntervalSince1970: now / 1000.0)
        let cal = Calendar.current
        if cal.isDate(d, inSameDayAs: n) { return timeOf(ms) }
        let df = DateFormatter()
        df.dateFormat = "EEE"
        return "\(df.string(from: d)) \(timeOf(ms))"
    }

    public static func siteName(_ domain: String) -> String {
        let known: [String: String] = [
            "youtube.com": "YouTube", "instagram.com": "Instagram", "tiktok.com": "TikTok",
            "reddit.com": "Reddit", "x.com": "X", "twitter.com": "Twitter",
            "facebook.com": "Facebook", "netflix.com": "Netflix", "hulu.com": "Hulu",
            "twitch.tv": "Twitch", "pinterest.com": "Pinterest", "linkedin.com": "LinkedIn",
            "discord.com": "Discord", "spotify.com": "Spotify", "amazon.com": "Amazon",
            "espn.com": "ESPN", "disneyplus.com": "Disney+", "roblox.com": "Roblox",
            "chess.com": "Chess.com", "snapchat.com": "Snapchat", "whatsapp.com": "WhatsApp",
            "primevideo.com": "Prime Video", "max.com": "Max"
        ]
        if let hit = known[domain.lowercased()] { return hit }
        let base = domain.split(separator: ".").first.map(String.init) ?? domain
        return base.prefix(1).uppercased() + base.dropFirst()
    }

    public static func normalizeDomain(_ raw: String) -> String? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if s.isEmpty { return nil }
        if let idx = s.range(of: "://") { s = String(s[idx.upperBound...]) }
        if let slash = s.firstIndex(of: "/") { s = String(s[..<slash]) }
        if let q = s.firstIndex(of: "?") { s = String(s[..<q]) }
        if let colon = s.firstIndex(of: ":") { s = String(s[..<colon]) }
        while s.hasPrefix("www.") || s.hasPrefix("m.") || s.hasPrefix("mobile.") {
            if s.hasPrefix("www.") { s.removeFirst(4) }
            else if s.hasPrefix("m.") { s.removeFirst(2) }
            else if s.hasPrefix("mobile.") { s.removeFirst(7) }
        }
        let pattern = #"^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$"#
        guard s.range(of: pattern, options: .regularExpression) != nil else { return nil }
        return s
    }

    public static func daysText(_ days: [Int]) -> String {
        let sorted = Array(Set(days)).sorted()
        if sorted.count == 7 { return "Every day" }
        if sorted == [1, 2, 3, 4, 5] { return "Weekdays" }
        if sorted == [0, 6] { return "Weekends" }
        let short = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
        return sorted.compactMap { (0..<7).contains($0) ? short[$0] : nil }.joined(separator: ", ")
    }
}
