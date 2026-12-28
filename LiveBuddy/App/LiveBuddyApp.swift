import SwiftUI

@main
struct LiveBuddyApp: App {
    @StateObject private var appState = AppState()
    @StateObject private var updates = UpdateCoordinator()
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Window("Settings", id: "settings") {
            SettingsView()
                .environmentObject(appState)
                .environmentObject(updates)
                .frame(minWidth: 560, minHeight: 520)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") { updates.checkForUpdates() }
                    .disabled(!updates.canCheckForUpdates)
            }
        }

        MenuBarExtra {
            MenuBarView()
                .environmentObject(appState)
        } label: {
            MenuBarLabel(isRunning: appState.isRunning) { openWindow in
                appState.openWindowAction = openWindow
                appDelegate.configure(with: appState)
                updates.start()
            }
        }
        .menuBarExtraStyle(.window)
    }
}

/// The menu bar item exists for the app's whole lifetime, unlike the Settings window, so launch setup runs here.
private struct MenuBarLabel: View {
    @Environment(\.openWindow) private var openWindow
    let isRunning: Bool
    let onLaunch: (OpenWindowAction) -> Void

    var body: some View {
        Label("LiveBuddy", systemImage: isRunning ? "captions.bubble.fill" : "captions.bubble")
            .onAppear { onLaunch(openWindow) }
    }
}

extension Notification.Name {
    static let showCaptionWindow = Notification.Name("LiveBuddyShowCaptionWindow")
}
