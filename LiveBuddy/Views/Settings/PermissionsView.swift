import AVFoundation
import SwiftUI

struct PermissionsView: View {
    @ObservedObject var permissions: PermissionsModel
    let audioSource: AudioSource

    var body: some View {
        Form {
            Section {
                PermissionRow(
                    symbol: "rectangle.inset.filled.badge.record",
                    title: "Screen & System Audio",
                    detail: screenDetail,
                    isGranted: permissions.screenGranted,
                    isRequired: audioSource != .microphone,
                    actionTitle: "Allow Access",
                    action: permissions.requestScreen
                )
                PermissionRow(
                    symbol: "mic",
                    title: "Microphone",
                    detail: microphoneDetail,
                    isGranted: permissions.microphoneGranted,
                    isRequired: audioSource != .screen,
                    actionTitle: permissions.microphoneBlocked ? "Open System Settings" : "Allow Access",
                    action: { Task { await permissions.requestMicrophone() } }
                )
            } footer: {
                Text("Audio source: \(audioSource.title). Only the permissions it uses are required.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .task {
            while !Task.isCancelled {
                permissions.refresh()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private var screenDetail: String {
        permissions.screenGranted
            ? "LiveBuddy can capture the audio playing on this Mac."
            : "Needed to caption audio playing on this Mac. Turn on Live Translate in System Settings. If it still shows as off here, quit and reopen the app."
    }

    private var microphoneDetail: String {
        switch permissions.microphone {
        case .authorized: "LiveBuddy can listen to your microphone."
        case .restricted: "Microphone access is restricted on this Mac."
        case .denied: "Access was denied. Turn on Live Translate in System Settings."
        default: "Needed to caption what you say."
        }
    }
}

private struct PermissionRow: View {
    let symbol: String
    let title: String
    let detail: String
    let isGranted: Bool
    let isRequired: Bool
    let actionTitle: String
    let action: () -> Void

    private var tint: Color { !isGranted && isRequired ? .orange : .accentColor }

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 18))
                .foregroundStyle(tint)
                .frame(width: 40, height: 40)
                .background(tint.opacity(0.18), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 3) {
                Text(title).fontWeight(.semibold)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            if isGranted {
                Label("Allowed", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            } else {
                Button(actionTitle, action: action)
                    .buttonStyle(.borderedProminent)
                    .tint(tint)
            }
        }
        .padding(.vertical, 6)
    }
}
