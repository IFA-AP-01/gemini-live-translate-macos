import SwiftUI

struct UpdatesView: View {
    @ObservedObject var updates: UpdateCoordinator

    var body: some View {
        Form {
            Section("Updates") {
                LabeledContent("Version", value: versionText)
                if updates.updateAvailable {
                    LabeledContent("Live Translate \(updates.latestVersion) is available") {
                        Button("Update…") { updates.checkForUpdates() }
                            .buttonStyle(.borderedProminent)
                    }
                }
                Toggle("Automatically check for updates", isOn: Binding(
                    get: { updates.automaticallyChecksForUpdates },
                    set: { updates.setAutomaticallyChecksForUpdates($0) }
                ))
                .disabled(!updates.isEnabled)
                LabeledContent {
                    Button("Check for Updates…") { updates.checkForUpdates() }
                        .disabled(!updates.canCheckForUpdates)
                } label: {
                    Text(lastCheckText).foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }

    private var versionText: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] as? String ?? "") (\(info?["CFBundleVersion"] as? String ?? ""))"
    }

    private var lastCheckText: String {
        guard updates.isEnabled else { return "Updates are not configured in this build" }
        guard let date = updates.lastUpdateCheckDate else { return "Never checked" }
        return "Last checked \(date.formatted(.relative(presentation: .named)))"
    }
}
