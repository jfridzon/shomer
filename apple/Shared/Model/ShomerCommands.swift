import Foundation

public enum ChangeKind: String, Equatable, Sendable {
    case tighten, loosen, neutral
}

/// Every rule modification sent to the Shomer daemon, matching src/core/commands.js.
public struct ShomerCommand: Encodable, Equatable, Sendable {
    public let type: String
    public let payload: [String: ShomerCrypto.JSONValue]

    public var jsonValue: ShomerCrypto.JSONValue {
        var map = payload
        map["type"] = .string(type)
        return .object(map)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: DynamicKey.self)
        try c.encode(type, forKey: DynamicKey("type"))
        for (k, v) in payload {
            try encodeJSONValue(v, forKey: DynamicKey(k), in: &c)
        }
    }

    private func encodeJSONValue(_ v: ShomerCrypto.JSONValue, forKey key: DynamicKey, in container: inout KeyedEncodingContainer<DynamicKey>) throws {
        switch v {
        case .null: try container.encodeNil(forKey: key)
        case .bool(let b): try container.encode(b, forKey: key)
        case .int(let i): try container.encode(i, forKey: key)
        case .double(let d): try container.encode(d, forKey: key)
        case .string(let s): try container.encode(s, forKey: key)
        case .array(let arr):
            var unkeyed = container.nestedUnkeyedContainer(forKey: key)
            for item in arr { try encodeUnkeyed(item, into: &unkeyed) }
        case .object(let obj):
            var nested = container.nestedContainer(keyedBy: DynamicKey.self, forKey: key)
            for (nk, nv) in obj { try encodeJSONValue(nv, forKey: DynamicKey(nk), in: &nested) }
        }
    }

    private func encodeUnkeyed(_ v: ShomerCrypto.JSONValue, into c: inout UnkeyedEncodingContainer) throws {
        switch v {
        case .null: try c.encodeNil()
        case .bool(let b): try c.encode(b)
        case .int(let i): try c.encode(i)
        case .double(let d): try c.encode(d)
        case .string(let s): try c.encode(s)
        case .array(let arr):
            var nested = c.nestedUnkeyedContainer()
            for item in arr { try encodeUnkeyed(item, into: &nested) }
        case .object(let obj):
            var nested = c.nestedContainer(keyedBy: DynamicKey.self)
            for (nk, nv) in obj { try encodeJSONValue(nv, forKey: DynamicKey(nk), in: &nested) }
        }
    }

    private struct DynamicKey: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init(_ string: String) { stringValue = string }
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    // MARK: - Builders

    public static func hello() -> ShomerCommand {
        ShomerCommand(type: "hello", payload: [:])
    }

    public static func focusStart(minutes: Double, untilMs: Double? = nil) -> ShomerCommand {
        let clamped = max(0.05, min(1440.0, (minutes * 100).rounded() / 100))
        var p: [String: ShomerCrypto.JSONValue] = ["minutes": .double(clamped)]
        if let untilMs {
            p["until"] = .double(untilMs)
        }
        return ShomerCommand(type: "focus.start", payload: p)
    }

    public static func focusStart(minutes: Int, untilMs: Double? = nil) -> ShomerCommand {
        focusStart(minutes: Double(minutes), untilMs: untilMs)
    }

    public static func focusEnd() -> ShomerCommand {
        ShomerCommand(type: "focus.end", payload: [:])
    }

    public static func limitAdd(name: String?, sites: [String], minutes: Int, days: [Int], sublimits: [String: Int]? = nil, pacing: PacingConfig? = nil) -> ShomerCommand {
        var p: [String: ShomerCrypto.JSONValue] = [
            "sites": .array(sites.map { .string($0) }),
            "minutes": .int(minutes),
            "days": .array(days.map { .int($0) }),
        ]
        if let name, !name.trimmingCharacters(in: .whitespaces).isEmpty {
            p["name"] = .string(String(name.trimmingCharacters(in: .whitespaces).prefix(40)))
        }
        if let sublimits, !sublimits.isEmpty {
            p["sublimits"] = .object(sublimits.mapValues { .int($0) })
        }
        if let pacing {
            p["pacing"] = pacingJSON(pacing)
        }
        return ShomerCommand(type: "limit.add", payload: p)
    }

    public static func limitUpdate(
        id: String,
        name: String? = nil,
        sites: [String]? = nil,
        minutes: Int? = nil,
        days: [Int]? = nil,
        sublimits: [String: Int]? = nil,
        pacing: PacingConfig? = nil
    ) -> ShomerCommand {
        var p: [String: ShomerCrypto.JSONValue] = ["id": .string(id)]
        if let name { p["name"] = .string(String(name.trimmingCharacters(in: .whitespaces).prefix(40))) }
        if let sites { p["sites"] = .array(sites.map { .string($0) }) }
        if let minutes { p["minutes"] = .int(minutes) }
        if let days { p["days"] = .array(days.map { .int($0) }) }
        if let sublimits { p["sublimits"] = .object(sublimits.mapValues { .int($0) }) }
        if let pacing { p["pacing"] = pacingJSON(pacing) }
        return ShomerCommand(type: "limit.update", payload: p)
    }

    public static func limitRemove(id: String) -> ShomerCommand {
        ShomerCommand(type: "limit.remove", payload: ["id": .string(id)])
    }

    /// End (trial: false) or restart the trial of an app limit such as Stremio.
    public static func appTrial(id: String, trial: Bool) -> ShomerCommand {
        ShomerCommand(type: "app.trial", payload: ["id": .string(id), "trial": .bool(trial)])
    }

    public static func limitExtend(id: String, minutes: Int) -> ShomerCommand {
        ShomerCommand(type: "limit.extend", payload: ["id": .string(id), "minutes": .int(minutes)])
    }

    public static func blockAdd(domain: String, window: TimeWindow? = nil) -> ShomerCommand {
        var p: [String: ShomerCrypto.JSONValue] = ["domain": .string(domain)]
        if let window {
            p["window"] = .object([
                "days": .array(window.days.map { .int($0) }),
                "from": .string(window.from),
                "to": .string(window.to),
            ])
        }
        return ShomerCommand(type: "block.add", payload: p)
    }

    public static func blockUpdate(id: String, on: Bool? = nil, window: TimeWindow?? = nil) -> ShomerCommand {
        var p: [String: ShomerCrypto.JSONValue] = ["id": .string(id)]
        if let on { p["on"] = .bool(on) }
        if let window {
            if let w = window {
                p["window"] = .object([
                    "days": .array(w.days.map { .int($0) }),
                    "from": .string(w.from),
                    "to": .string(w.to),
                ])
            } else {
                p["window"] = .null
            }
        }
        return ShomerCommand(type: "block.update", payload: p)
    }

    public static func blockRemove(id: String) -> ShomerCommand {
        ShomerCommand(type: "block.remove", payload: ["id": .string(id)])
    }

    public static func quietSet(on: Bool, from: String? = nil, to: String? = nil) -> ShomerCommand {
        var p: [String: ShomerCrypto.JSONValue] = ["on": .bool(on)]
        if let from { p["from"] = .string(from) }
        if let to { p["to"] = .string(to) }
        return ShomerCommand(type: "quiet.set", payload: p)
    }

    public static func adultSet(on: Bool) -> ShomerCommand {
        ShomerCommand(type: "adult.set", payload: ["on": .bool(on)])
    }

    public static func privateSet(on: Bool) -> ShomerCommand {
        ShomerCommand(type: "private.set", payload: ["on": .bool(on)])
    }

    public static func commitSet(level: String, newPassword: String? = nil, newGuardian: String? = nil) -> ShomerCommand {
        var p: [String: ShomerCrypto.JSONValue] = ["level": .string(level)]
        if let newPassword, !newPassword.isEmpty { p["newPassword"] = .string(newPassword) }
        if let newGuardian, !newGuardian.isEmpty { p["newGuardian"] = .string(newGuardian) }
        return ShomerCommand(type: "commit.set", payload: p)
    }

    public static func uninstallRequest() -> ShomerCommand {
        ShomerCommand(type: "uninstall.request", payload: [:])
    }

    public static func pendingCancel(id: String) -> ShomerCommand {
        ShomerCommand(type: "pending.cancel", payload: ["id": .string(id)])
    }

    public static func pendingApply(id: String) -> ShomerCommand {
        ShomerCommand(type: "pending.apply", payload: ["id": .string(id)])
    }

    public static func settingsSet(deviceName: String? = nil, resetHour: Int? = nil) -> ShomerCommand {
        var p: [String: ShomerCrypto.JSONValue] = [:]
        if let deviceName { p["deviceName"] = .string(deviceName) }
        if let resetHour { p["resetHour"] = .int(resetHour) }
        return ShomerCommand(type: "settings.set", payload: p)
    }

    public static func syncSet(lan: Bool? = nil, githubRepo: String? = nil, githubToken: String? = nil, clearGithub: Bool = false) -> ShomerCommand {
        var p: [String: ShomerCrypto.JSONValue] = [:]
        if let lan { p["lan"] = .bool(lan) }
        if clearGithub {
            p["github"] = .null
        } else if let repo = githubRepo, let token = githubToken {
            p["github"] = .object(["repo": .string(repo), "token": .string(token)])
        }
        return ShomerCommand(type: "sync.set", payload: p)
    }

    public static func phoneRemove(id: String) -> ShomerCommand {
        ShomerCommand(type: "phone.remove", payload: ["id": .string(id)])
    }

    private static func pacingJSON(_ p: PacingConfig) -> ShomerCrypto.JSONValue {
        .object([
            "breakMinutes": .int(p.breakMinutes),
            "cooldownMinutes": .int(p.cooldownMinutes),
            "enabled": .bool(p.enabled),
            "graceMinutes": .int(p.graceMinutes),
            "maxMultiplier": .double(p.maxMultiplier),
            "rampMinutes": .int(p.rampMinutes),
        ])
    }

    // MARK: - Classification (matches src/core/commands.js)

    public static func classify(_ cmd: ShomerCommand, against config: PublicConfig) -> ChangeKind {
        switch cmd.type {
        case "limit.add", "block.add", "pending.cancel", "focus.start", "hello":
            return .tighten
        case "limit.remove", "limit.extend", "uninstall.request", "focus.end":
            return .loosen
        case "limit.update":
            guard case .string(let id) = cmd.payload["id"],
                  let old = config.limits.first(where: { $0.id == id }) else { return .neutral }
            var loosen = false, tighten = false
            if case .int(let m) = cmd.payload["minutes"] {
                if m > old.minutes { loosen = true }
                else if m < old.minutes { tighten = true }
            }
            if case .array(let arr) = cmd.payload["sites"] {
                let newSites = arr.compactMap { if case .string(let s) = $0 { return s } else { return nil } }
                if old.sites.contains(where: { !newSites.contains($0) }) { loosen = true }
                if newSites.contains(where: { !old.sites.contains($0) }) { tighten = true }
            }
            if case .array(let arr) = cmd.payload["days"] {
                let newDays = arr.compactMap { if case .int(let d) = $0 { return d } else { return nil } }
                if old.days.contains(where: { !newDays.contains($0) }) { loosen = true }
                if newDays.contains(where: { !old.days.contains($0) }) { tighten = true }
            }
            if case .object(let subObj) = cmd.payload["sublimits"] {
                let oldSub = old.sublimits ?? [:]
                var newSub: [String: Int] = [:]
                for (k, v) in subObj { if case .int(let m) = v { newSub[k] = m } }
                for (d, om) in oldSub {
                    if let nm = newSub[d] {
                        if nm > om { loosen = true } else if nm < om { tighten = true }
                    } else { loosen = true }
                }
                for d in newSub.keys where oldSub[d] == nil { tighten = true }
            }
            if case .object(let pObj) = cmd.payload["pacing"] {
                let op = old.pacing ?? .off
                let en = { () -> Bool in if case .bool(let b) = pObj["enabled"] { return b }; return op.enabled }()
                let gr = { () -> Int in if case .int(let x) = pObj["graceMinutes"] { return x }; return op.graceMinutes }()
                let rm = { () -> Int in if case .int(let x) = pObj["rampMinutes"] { return x }; return op.rampMinutes }()
                let cl = { () -> Int in if case .int(let x) = pObj["cooldownMinutes"] { return x }; return op.cooldownMinutes }()
                let br = { () -> Int in if case .int(let x) = pObj["breakMinutes"] { return x }; return op.breakMinutes }()
                let mx: Double = {
                    if case .double(let d) = pObj["maxMultiplier"] { return d }
                    if case .int(let i) = pObj["maxMultiplier"] { return Double(i) }
                    return op.maxMultiplier
                }()
                if !op.enabled && en { tighten = true }
                else if op.enabled && !en { loosen = true }
                else if op.enabled && en {
                    if gr > op.graceMinutes || rm > op.rampMinutes || mx < op.maxMultiplier || cl < op.cooldownMinutes || br < op.breakMinutes { loosen = true }
                    if gr < op.graceMinutes || rm < op.rampMinutes || mx > op.maxMultiplier || cl > op.cooldownMinutes || br > op.breakMinutes { tighten = true }
                }
            }
            if loosen { return .loosen }
            return tighten ? .tighten : .neutral
        case "block.update":
            guard case .string(let id) = cmd.payload["id"],
                  let old = config.blocked.first(where: { $0.id == id }) else { return .neutral }
            if case .bool(let on) = cmd.payload["on"] {
                if old.on && !on { return .loosen }
                if !old.on && on { return .tighten }
            }
            return .neutral
        case "block.remove":
            guard case .string(let id) = cmd.payload["id"],
                  let old = config.blocked.first(where: { $0.id == id }) else { return .neutral }
            return old.on ? .loosen : .neutral
        case "quiet.set":
            let q = config.quiet
            let on = { () -> Bool in if case .bool(let b) = cmd.payload["on"] { return b }; return q.on }()
            if !q.on { return on ? .tighten : .neutral }
            if !on { return .loosen }
            return .neutral
        case "adult.set":
            guard case .bool(let on) = cmd.payload["on"] else { return .neutral }
            return on == config.adult.on ? .neutral : on ? .tighten : .loosen
        case "private.set":
            guard case .bool(let on) = cmd.payload["on"] else { return .neutral }
            return on == config.privateWindows ? .neutral : on ? .tighten : .loosen
        case "commit.set":
            let rank = ["off": 0, "firm": 1, "locked": 2]
            guard case .string(let lvl) = cmd.payload["level"],
                  let target = rank[lvl], let current = rank[config.commitment.level] else { return .neutral }
            if target > current { return .tighten }
            if target < current { return .loosen }
            if cmd.payload["newPassword"] != nil || cmd.payload["newGuardian"] != nil { return .loosen }
            return .neutral
        case "settings.set":
            if case .int(let h) = cmd.payload["resetHour"], h != config.resetHour { return .loosen }
            return .neutral
        default:
            return .neutral
        }
    }
}
