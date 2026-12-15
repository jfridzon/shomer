import Foundation
import SwiftUI

public enum MacSection: String, CaseIterable, Identifiable {
    case today, insights, limits, blocked, phone, settings

    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .today: return "Today"
        case .insights: return "Insights"
        case .limits: return "Limits"
        case .blocked: return "Blocked sites"
        case .phone: return "Phone"
        case .settings: return "Settings"
        }
    }

    public var icon: String {
        switch self {
        case .today: return "gauge.with.dots.needle.33percent"
        case .insights: return "chart.xyaxis.line"
        case .limits: return "timer"
        case .blocked: return "nosign"
        case .phone: return "iphone.and.arrow.forward"
        case .settings: return "gearshape"
        }
    }
}

public struct AuthPrompt: Identifiable {
    public let id = UUID()
    public let cmd: ShomerCommand
    public let auth: String
    public let delayMs: Double
    public let summary: String
    public let okMessage: String?
}

@MainActor
@Observable
public final class MacStore {
    public var snapshot: ShomerSnapshot?
    public var section: MacSection = .today
    public var errorText: String?
    public var toastText: String?
    public var authPrompt: AuthPrompt?
    public var authError: String?
    public var authSubmitting = false
    public var pairingResponse: PairingLinkResponse?

    public var prefs: UserPreferences {
        didSet { ShomerAppGroup.write(prefs, filename: "preferences.json") }
    }

    public let client = LocalMacClient()
    /// Ticks the live timer between snapshots, never backwards.
    public let live = LiveTimerTracker()
    private var pollTimer: Timer?
    private var toastTask: Task<Void, Never>?

    public init() {
        self.prefs = ShomerAppGroup.read(UserPreferences.self, filename: "preferences.json") ?? UserPreferences()
    }

    public func startPolling() {
        Task { await refresh() }
        pollTimer?.invalidate()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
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
        do {
            let snap = try await client.fetchState()
            live.ingest(snap)
            snapshot = snap
            errorText = nil
            ShomerNotifier.shared.process(snapshot: snap)
        } catch {
            if snapshot == nil {
                errorText = error.localizedDescription
            }
        }
    }

    public func showToast(_ text: String) {
        toastTask?.cancel()
        toastText = text
        toastTask = Task {
            try? await Task.sleep(for: .seconds(3.2))
            guard !Task.isCancelled else { return }
            toastText = nil
        }
    }

    public func act(_ cmd: ShomerCommand, ok: String? = nil) async {
        do {
            let res = try await client.sendCommand(cmd)
            switch res.status {
            case "applied":
                if prefs.soundStyle != .off {
                    if cmd.type == "focus.start" { ShomerSoundPlayer.shared.play(prefs.soundStyle, unlock: false) }
                    else if cmd.type == "focus.end" { ShomerSoundPlayer.shared.play(prefs.soundStyle, unlock: true) }
                }
                showToast(ok ?? res.summary ?? "Saved")
                await refresh()
            case "pending":
                if let at = res.applyAt {
                    showToast("\(res.summary ?? "Change"): waits until \(ShomerFormat.untilText(at))")
                } else {
                    showToast(res.summary ?? "Waiting")
                }
                await refresh()
            case "needs_auth":
                authError = nil
                authPrompt = AuthPrompt(
                    cmd: cmd,
                    auth: res.auth ?? "guardian",
                    delayMs: res.delayMs ?? 0,
                    summary: res.summary ?? "Confirm change",
                    okMessage: ok
                )
            case "locked_out":
                if let u = res.until {
                    showToast("Too many wrong passwords. Try again at \(ShomerFormat.timeOf(u)).")
                } else {
                    showToast("Too many wrong passwords.")
                }
            default:
                showToast(res.error ?? "That did not work.")
            }
        } catch {
            showToast(error.localizedDescription)
        }
    }

    public func submitAuth(password: String) async {
        guard let prompt = authPrompt else { return }
        authSubmitting = true
        authError = nil
        defer { authSubmitting = false }
        do {
            let res = try await client.sendCommand(prompt.cmd, password: password)
            switch res.status {
            case "wrong_password":
                authError = "Wrong password."
            case "locked_out":
                authError = res.until.map { "Too many tries. Wait until \(ShomerFormat.timeOf($0))." } ?? "Locked out."
            case "applied":
                authPrompt = nil
                showToast(prompt.okMessage ?? res.summary ?? "Applied")
                await refresh()
            case "pending":
                authPrompt = nil
                if let at = res.applyAt {
                    showToast("\(res.summary ?? "Change"): waits until \(ShomerFormat.untilText(at))")
                }
                await refresh()
            default:
                authError = res.error ?? "That did not work."
            }
        } catch {
            authError = error.localizedDescription
        }
    }

    public func generatePairingCode() async {
        do {
            pairingResponse = try await client.createPairingLink()
        } catch {
            showToast(error.localizedDescription)
        }
    }

    public func iconURL(for domain: String) -> URL? {
        client.iconURL(for: domain)
    }
}
