import SwiftUI

/// Form rows to choose the spoken language and to download or delete its speech model.
struct LocalModelRows: View {
    @EnvironmentObject private var appState: AppState
    @ObservedObject var store: LocalModelStore

    private var pack: LocalSpeechPack? {
        LocalSpeechPack.pack(for: appState.settings.localLanguageCode)
    }

    var body: some View {
        MenuPickerRow(title: "Spoken language", selection: appState.binding(\.localLanguageCode)) {
            ForEach(LocalSpeechPack.languages) { language in
                Text(language.name).tag(language.id)
            }
        }
        if let pack {
            modelRow(pack)
            if let error = store.errors[pack.id] {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
    }

    private func modelRow(_ pack: LocalSpeechPack) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Speech model")
                Text(pack.languages.map(\.name).joined(separator: ", "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            if let progress = store.downloads[pack.id] {
                ProgressView(progress)
                    .labelsHidden()
                    .frame(width: 120)
                Button("Cancel") { store.cancelDownload(pack) }
            } else if store.installedPackIDs.contains(pack.id) {
                Label("Downloaded", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .fixedSize()
                Button("Delete", role: .destructive) { store.delete(pack) }
                    .disabled(appState.isRunning && appState.settings.activeProvider == .tinyASR)
            } else {
                Button("Download (\(pack.downloadSize.formatted(.byteCount(style: .file))))") {
                    Task { await store.download(pack) }
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }
}
