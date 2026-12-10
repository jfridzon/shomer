import AppIntents
import Foundation

#if os(iOS)
import ActivityKit
import WidgetKit

public struct FocusActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        public var endDate: Date
        public var deviceName: String
        public var limitCount: Int

        public init(endDate: Date, deviceName: String, limitCount: Int) {
            self.endDate = endDate
            self.deviceName = deviceName
            self.limitCount = limitCount
        }
    }

    public var startedAt: Date

    public init(startedAt: Date) {
        self.startedAt = startedAt
    }
}

public enum ShomerLiveActivity {
    @MainActor private static var endTask: Task<Void, Never>?

    @MainActor
    public static func cleanupExpired() async {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let now = Date()
        for act in Activity<FocusActivityAttributes>.activities {
            if act.activityState != .active || act.content.state.endDate <= now {
                await act.end(nil, dismissalPolicy: .immediate)
            }
        }
    }

    @MainActor
    public static func sync(with snapshot: ShomerSnapshot) async {
        endTask?.cancel()
        endTask = nil
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let existing = Activity<FocusActivityAttributes>.activities
        let nowSec = Date().timeIntervalSince1970

        if let focus = snapshot.state.focus, focus.end / 1000.0 > nowSec {
            let startDate = Date(timeIntervalSince1970: focus.start / 1000.0)
            let end = Date(timeIntervalSince1970: focus.end / 1000.0)
            let state = FocusActivityAttributes.ContentState(
                endDate: end,
                deviceName: snapshot.config.deviceName,
                limitCount: snapshot.state.limits.count
            )

            // Only update an existing activity if it is still .active, unexpired, and belongs to this exact Focus session.
            let nowDate = Date()
            var reusable: Activity<FocusActivityAttributes>?
            for act in existing {
                let isActive = act.activityState == .active
                let isFresh = (act.content.staleDate ?? .distantFuture) > nowDate
                let sameSession = abs(act.attributes.startedAt.timeIntervalSince1970 - startDate.timeIntervalSince1970) < 4
                if isActive && isFresh && sameSession && reusable == nil {
                    reusable = act
                }
            }

            if let reusable {
                await reusable.update(ActivityContent(state: state, staleDate: end))
                for other in existing where other.id != reusable.id {
                    await other.end(nil, dismissalPolicy: .immediate)
                }
            } else {
                for old in existing {
                    await old.end(nil, dismissalPolicy: .immediate)
                }
                let attrs = FocusActivityAttributes(startedAt: startDate)
                _ = try? Activity.request(
                    attributes: attrs,
                    content: ActivityContent(state: state, staleDate: end)
                )
            }

            let waitSec = max(0.25, end.timeIntervalSinceNow + 0.15)
            endTask = Task { @MainActor in
                try? await Task.sleep(for: .seconds(waitSec))
                guard !Task.isCancelled else { return }
                for act in Activity<FocusActivityAttributes>.activities {
                    await act.end(nil, dismissalPolicy: .immediate)
                }
            }
        } else {
            for act in existing {
                await act.end(nil, dismissalPolicy: .immediate)
            }
        }
    }
}

public struct StartFocusIntent: AppIntent {
    public static var title: LocalizedStringResource = "Start Focus on Mac"
    public static var description = IntentDescription("Blocks limited sites on your Mac for a set duration.")

    @Parameter(title: "Minutes", default: 25)
    public var minutes: Int

    public init() {}
    public init(minutes: Int) { self.minutes = minutes }

    public func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let pairing = ShomerAppGroup.read(PairingPayload.self, filename: "pairing.json") else {
            return .result(dialog: "Pair Shomer with your computer first.")
        }
        let prefs = ShomerAppGroup.read(UserPreferences.self, filename: "preferences.json") ?? UserPreferences()
        let client = PhoneRemoteClient(pairing: pairing)
        let res = try await client.sendCommand(.focusStart(minutes: max(5, min(720, minutes))), from: prefs.phoneName)
        if let (snap, _) = try? await client.fetchState() {
            ShomerAppGroup.write(snap, filename: "snapshot.json")
            await ShomerLiveActivity.sync(with: snap)
        }
        WidgetCenter.shared.reloadAllTimelines()
        if res.status == "error" {
            return .result(dialog: IntentDialog(stringLiteral: res.error ?? "Could not start Focus."))
        }
        return .result(dialog: IntentDialog(stringLiteral: "Focus started on \(pairing.n) for \(minutes)m."))
    }
}

public struct RefreshShomerIntent: AppIntent {
    public static var title: LocalizedStringResource = "Refresh Shomer Status"
    public static var description = IntentDescription("Fetches the latest site limits from your Mac.")

    public init() {}

    public func perform() async throws -> some IntentResult {
        if let pairing = ShomerAppGroup.read(PairingPayload.self, filename: "pairing.json") {
            let client = PhoneRemoteClient(pairing: pairing)
            if let (snap, _) = try? await client.fetchState() {
                ShomerAppGroup.write(snap, filename: "snapshot.json")
                await ShomerLiveActivity.sync(with: snap)
            }
        }
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}
#endif
