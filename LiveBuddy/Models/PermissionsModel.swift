import AppKit
import AVFoundation
import Combine
import CoreGraphics

@MainActor
final class PermissionsModel: ObservableObject {
    @Published private(set) var screenGranted = CGPreflightScreenCaptureAccess()
    @Published private(set) var microphone = AVCaptureDevice.authorizationStatus(for: .audio)

    private var observer: NSObjectProtocol?

    init() {
        observer = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    var microphoneGranted: Bool { microphone == .authorized }
    var microphoneUndecided: Bool { microphone == .notDetermined }
    var microphoneBlocked: Bool { microphone == .denied || microphone == .restricted }

    func isGranted(for source: AudioSource) -> Bool {
        switch source {
        case .screen: screenGranted
        case .microphone: microphoneGranted
        case .both: screenGranted && microphoneGranted
        }
    }

    func refresh() {
        let screen = CGPreflightScreenCaptureAccess()
        if screen != screenGranted { screenGranted = screen }
        let audio = AVCaptureDevice.authorizationStatus(for: .audio)
        if audio != microphone { microphone = audio }
    }

    /// The request adds LiveBuddy to the System Settings list; macOS only shows its own prompt the first time.
    func requestScreen() {
        refresh()
        guard !screenGranted else { return }
        if !CGRequestScreenCaptureAccess() {
            openSystemSettings("Privacy_ScreenCapture")
        }
        refresh()
    }

    func requestMicrophone() async {
        refresh()
        switch microphone {
        case .authorized:
            break
        case .notDetermined:
            _ = await AVCaptureDevice.requestAccess(for: .audio)
            refresh()
        default:
            openSystemSettings("Privacy_Microphone")
        }
    }

    private func openSystemSettings(_ pane: String) {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?\(pane)") else { return }
        NSWorkspace.shared.open(url)
    }
}
