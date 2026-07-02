import SwiftUI

@main
struct HermesApp: App {
    @StateObject private var appState = AppState()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(appState)
                .tint(HermesTheme.accent)
                .preferredColorScheme(.dark)
        }
    }
}
