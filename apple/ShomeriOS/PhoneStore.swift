import Foundation
import SwiftUI
import UIKit
import WidgetKit

public struct PhoneAuthPrompt: Identifiable {
    public let id = UUID()
    public let cmd: ShomerCommand
    public let auth: String
    public let delayMs: Double
    public let summary: String
    public let okMessage: String?
}

public struct SentRelayItem: Identifiable {
    public let id: String
    public let what: String
    public let okMessage: String?
    public let sentAt: Date
}

@MainActor
@Observable
public final class PhoneStore {
    public var pairing: PairingPayload?
    public var snapshot: ShomerSnapshot?
    public var via: PhoneRemoteClient.Transport?
    public var lastSyncedAt: Date?
    public var errorText: String?
    public var toastText: String?
    public var sentItems: [SentRelayItem] = []
    public var authPrompt: PhoneAuthPrompt?
    public var authError: String?
    public var authSubmitting = false
    /// The selected tab, so any screen can send you to another one.
    public var tab: String = ProcessInfo.processInfo.environment["SHOMER_TAB"] ?? "today"

    public var prefs: UserPreferences {
        didSet { if !PhoneSnapshots.enabled { ShomerAppGroup.write(prefs, filename: "preferences.json") } }
    }

    private var client: PhoneRemoteClient?
    /// Ticks the live timer between snapshots, never backwards.
    public let live = LiveTimerTracker()
    private var pollTimer: Timer?
    private var toastTask: Task<Void, Never>?

    public init() {
        var loadedPrefs = ShomerAppGroup.read(UserPreferences.self, filename: "preferences.json") ?? UserPreferences()
        if loadedPrefs.phoneName.isEmpty || loadedPrefs.phoneName == "iPhone" {
            loadedPrefs.phoneName = UIDevice.current.name
        }
        if PhoneSnapshots.enabled {
            // demo settings that show every part of the app, never written to disk
            loadedPrefs.phoneName = "iPhone"
            loadedPrefs.goalMinutes = Int(ProcessInfo.processInfo.environment["SHOMER_SNAP_GOAL"] ?? "") ?? 150
        }
        self.prefs = loadedPrefs
        self.pairing = ShomerAppGroup.read(PairingPayload.self, filename: "pairing.json")
        self.snapshot = ShomerAppGroup.read(ShomerSnapshot.self, filename: "snapshot.json")
        if let pairing {
            self.client = PhoneRemoteClient(pairing: pairing)
        }
        // Screenshots: the Simulator, this app running on a Mac, or an iPhone in snapshot mode (PhoneSnapshots) can be
        // paired with a demo service at launch. On an iPhone it stays in memory, so the real pairing is untouched.
        #if targetEnvironment(simulator)
        let devPairing = true
        #else
        let devPairing = ProcessInfo.processInfo.isiOSAppOnMac || PhoneSnapshots.enabled
        #endif
        if devPairing, let raw = ProcessInfo.processInfo.environment["SHOMER_SIM_PAIR"],
           let simPair = PairingPayload.parse(from: raw) {
            self.pairing = simPair
            self.client = PhoneRemoteClient(pairing: simPair)
            if PhoneSnapshots.enabled {
                self.snapshot = nil // nothing of the real computer on screen
            } else {
                ShomerAppGroup.write(simPair, filename: "pairing.json")
            }
        }
    }

    public func pair(with payload: PairingPayload) async -> String? {
        let newClient = PhoneRemoteClient(pairing: payload)
        do {
            let res = try await newClient.sendCommand(.hello(), from: prefs.phoneName)
            if res.status == "error" {
                return res.error ?? "Could not pair with \(payload.n)."
            }
            self.pairing = payload
            self.client = newClient
            ShomerAppGroup.write(payload, filename: "pairing.json")
            if prefs.soundStyle != .off {
                ShomerSoundPlayer.shared.play(prefs.soundStyle, unlock: false)
            }
            await refresh()
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    public func unpair() {
        stopPolling()
        pairing = nil
        snapshot = nil
        client = nil
        via = nil
        errorText = nil
        sentItems = []
        ShomerAppGroup.remove(filename: "pairing.json")
        ShomerAppGroup.remove(filename: "snapshot.json")
        WidgetCenter.shared.reloadAllTimelines()
        Task {
            await ShomerLiveActivity.sync(with: emptyFallbackSnapshot())
        }
    }

    public func startPolling() {
        guard client != nil else { return }
        Task { await refresh() }
        pollTimer?.invalidate()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 4.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                await self?.refresh()
            }
        }
    }

    public func stopPolling() {
        pollTimer?.invalidate()
        pollTimer = nil
    }

    public func refresh() async {
        guard let client else { return }
        do {
            let (snap, tr) = try await client.fetchState()
            live.ingest(snap)
            self.snapshot = snap
            self.via = tr
            self.lastSyncedAt = .now
            self.errorText = nil
            if PhoneSnapshots.enabled { return } // demo data never reaches widgets, notifications or the Lock Screen
            ShomerAppGroup.write(snap, filename: "snapshot.json")
            ShomerNotifier.shared.process(snapshot: snap)

            // Match GitHub relay results
            for r in snap.results ?? [] {
                if let idx = sentItems.firstIndex(where: { $0.id == r.id }) {
                    let item = sentItems.remove(at: idx)
                    handleResult(r, ok: item.okMessage, cmd: nil)
                }
            }
            sentItems.removeAll { Date().timeIntervalSince($0.sentAt) > 900 }

            WidgetCenter.shared.reloadAllTimelines()
            await ShomerLiveActivity.sync(with: snap)
        } catch let e as ClientError {
            self.errorText = e.localizedDescription
            if case .unpaired = e {
                unpair()
            }
        } catch {
            self.errorText = error.localizedDescription
        }
    }

    public func act(_ cmd: ShomerCommand, ok: String? = nil) async {
        guard let client, let snap = snapshot else { return }
        // An app limit on trial (Stremio) changes freely from the phone too: no password, no "on the computer".
        if case .string(let id) = cmd.payload["id"], snap.config.limits.first(where: { $0.id == id })?.isTrial == true {
            await send(client: client, cmd: cmd, ok: ok)
            return
        }
        let kind = ShomerCommand.classify(cmd, against: snap.config)
        if kind == .loosen, let msg = snap.managed?.phone {
            showToast(msg)
            return
        }
        let level = snap.config.commitment.level
        if kind == .loosen && level != "off" {
            let auth = level == "firm" ? "password" : "guardian"
            authError = nil
            authPrompt = PhoneAuthPrompt(
                cmd: cmd,
                auth: auth,
                delayMs: level == "locked" ? 86_400_000 : 900_000,
                summary: describe(cmd),
                okMessage: ok
            )
            return
        }
        await send(client: client, cmd: cmd, ok: ok)
    }

    public func submitAuth(password: String) async {
        guard let prompt = authPrompt, let client, let snap = snapshot else { return }
        authSubmitting = true
        authError = nil
        defer { authSubmitting = false }
        let salt = prompt.auth == "guardian" ? snap.config.commitment.salts.guardian : snap.config.commitment.salts.password
        let iter = prompt.auth == "guardian" ? snap.config.commitment.iter.guardian : snap.config.commitment.iter.password
        await send(client: client, cmd: prompt.cmd, ok: prompt.okMessage, password: password, salt: salt, iter: iter)
        if authError == nil {
            authPrompt = nil
        }
    }

    private func send(client: PhoneRemoteClient, cmd: ShomerCommand, ok: String?, password: String? = nil, salt: String? = nil, iter: Int? = nil) async {
        do {
            let res = try await client.sendCommand(cmd, from: prefs.phoneName, password: password, salt: salt, iterations: iter)
            handleResult(res, ok: ok, cmd: cmd)
            await refresh()
        } catch {
            showToast(error.localizedDescription)
        }
    }

    private func handleResult(_ r: CommandResult, ok: String?, cmd: ShomerCommand?) {
        switch r.status {
        case "applied":
            if prefs.soundStyle != .off {
                if cmd?.type == "focus.start" { ShomerSoundPlayer.shared.play(prefs.soundStyle, unlock: false) }
                else if cmd?.type == "focus.end" { ShomerSoundPlayer.shared.play(prefs.soundStyle, unlock: true) }
            }
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            showToast(ok ?? r.summary ?? "Saved")
        case "pending":
            if let at = r.applyAt {
                showToast("\(r.summary ?? "Change"): waits until \(ShomerFormat.untilText(at))")
            } else {
                showToast(r.summary ?? "Waiting")
            }
        case "wrong_password":
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            if authPrompt != nil { authError = "Wrong password." }
            else { showToast("Wrong password.") }
        case "locked_out":
            let msg = r.until.map { "Too many tries. Wait until \(ShomerFormat.timeOf($0))." } ?? "Too many tries."
            if authPrompt != nil { authError = msg } else { showToast(msg) }
        case "sent":
            if let id = r.id {
                sentItems.append(SentRelayItem(id: id, what: cmd.map(describe) ?? "Change", okMessage: ok, sentAt: .now))
            }
            showToast("Sent. Your computer picks it up within a minute.")
        default:
            showToast(r.error ?? "That did not work.")
        }
    }

    public func showToast(_ text: String) {
        toastTask?.cancel()
        toastText = text
        toastTask = Task {
            try? await Task.sleep(for: .seconds(3.4))
            guard !Task.isCancelled else { return }
            toastText = nil
        }
    }

    /// Can a loosening change (more time, removing a block, ending Focus) be made from this phone? Not when the
    /// Mac's Shomer only loosens on the computer, except for an app limit still on trial.
    public func canLoosen(limitId: String? = nil) -> Bool {
        guard let snap = snapshot else { return false }
        if let limitId, snap.config.limits.first(where: { $0.id == limitId })?.isTrial == true { return true }
        return snap.managed?.phone == nil
    }

    /// "Wi-Fi · just now", "GitHub · 2 min ago", or why it is not connected.
    public var connectionText: String {
        if errorText != nil { return "Not reachable" }
        let via = via?.rawValue ?? (pairing?.l != nil ? "Wi-Fi" : "GitHub")
        guard let at = lastSyncedAt else { return via }
        let s = Int(Date().timeIntervalSince(at))
        return s < 10 ? "\(via) · just now" : s < 60 ? "\(via) · \(s)s ago" : "\(via) · \(s / 60) min ago"
    }

    public func iconURL(for domain: String) -> URL? {
        client?.iconURL(for: domain, snapshot: snapshot)
    }

    private func describe(_ c: ShomerCommand) -> String {
        switch c.type {
        case "focus.start":
            if case .double(let m) = c.payload["minutes"] {
                return m < 1 ? "Focus for \(max(1, Int((m * 60).rounded())))s" : "Focus for \(ShomerFormat.hm(m))"
            }
            if case .int(let m) = c.payload["minutes"] { return "Focus for \(ShomerFormat.hm(Double(m)))" }
            return "Start Focus"
        case "focus.end": return "End Focus early"
        case "limit.add": return "Add a limit"
        case "limit.update": return "Update limit"
        case "limit.extend": return "Add time today"
        case "block.add": return "Block a site"
        default: return "Change"
        }
    }

    private func emptyFallbackSnapshot() -> ShomerSnapshot {
        let json = #"{"version":"1.0.0","now":0,"platform":"mac","config":{"setupDone":true,"deviceName":"Mac","resetHour":4,"limits":[],"blocked":[],"quiet":{"on":false,"from":"23:00","to":"04:00"},"adult":{"on":true},"privateWindows":false,"commitment":{"level":"off","hasPassword":false,"hasGuardian":false,"salts":{},"iter":{}},"sync":{"lan":false,"paired":false},"phones":[]},"state":{"day":"2026-01-01","nextReset":0,"limits":[],"blocked":[]},"days":[],"history":{},"top":[],"events":[],"pending":[],"agent":{"connected":false}}"#
        return try! JSONDecoder().decode(ShomerSnapshot.self, from: Data(json.utf8))
    }
}
