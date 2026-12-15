import SwiftUI

@main
struct ShomeriOSApp: App {
    @State private var store = PhoneStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            PhoneRootView()
                .environment(store)
                .onOpenURL { url in
                    if let payload = PairingPayload.parse(from: url.absoluteString) {
                        Task { _ = await store.pair(with: payload) }
                    }
                }
                .task {
                    if PhoneSnapshots.enabled { await PhoneSnapshots.run(store) }
                }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active {
                        Task { await ShomerLiveActivity.cleanupExpired() }
                        store.startPolling()
                    } else if phase == .background {
                        store.stopPolling()
                    }
                }
        }
    }
}
