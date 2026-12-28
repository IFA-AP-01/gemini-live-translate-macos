import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var captionPanel: CaptionPanelController?
    private weak var appState: AppState?
    private var showCaptionObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
    }

    /// SwiftUI only reopens a closed Settings window. This also brings back one that is minimized or behind other windows.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        guard let appState else { return true }
        appState.openSettingsWindow()
        return false
    }

    func configure(with appState: AppState) {
        guard self.appState !== appState else { return }
        self.appState = appState
        let panel = CaptionPanelController(appState: appState)
        captionPanel = panel
        if appState.isProviderConfigured {
            panel.show()
        } else {
            appState.openSettingsWindow()
            appState.showSetupSheet = true
        }
        showCaptionObserver = NotificationCenter.default.addObserver(
            forName: .showCaptionWindow,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                if self?.appState?.isProviderConfigured == true {
                    self?.captionPanel?.show()
                } else {
                    self?.appState?.openSettingsWindow()
                    self?.appState?.showSetupSheet = true
                }
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        Task { await appState?.stop() }
        if let showCaptionObserver {
            NotificationCenter.default.removeObserver(showCaptionObserver)
        }
    }
}
