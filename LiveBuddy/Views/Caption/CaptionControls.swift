import SwiftUI

/// The caption window's single control button. Its popover holds playback, provider, language and display options.
struct CaptionControlsButton: View {
    @Binding var isPresented: Bool

    var body: some View {
        Button {
            isPresented.toggle()
        } label: {
            Image(systemName: "slider.horizontal.3")
                .font(.system(size: 13, weight: .bold))
                .frame(width: 28, height: 28)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.black)
        .background(CaptionControlBackground())
        .help("Caption controls")
        .popover(isPresented: $isPresented, arrowEdge: .top) {
            CaptionControls()
        }
    }
}

/// Solid white, because the buttons float over whatever is on the desktop.
struct CaptionControlBackground: View {
    var body: some View {
        Circle()
            .fill(.white)
            .overlay(Circle().strokeBorder(.black.opacity(0.25), lineWidth: 1))
    }
}

private struct CaptionControls: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            playback
            Divider()
            MenuPickerRow(title: "Provider", selection: appState.binding(\.activeProvider)) {
                ForEach(AIProvider.allCases) { provider in
                    Text(provider.title).tag(provider)
                }
            }
            languageOptions
            Divider()
            sliderRow(symbol: "circle.lefthalf.filled", title: "Transparency", value: appState.binding(\.backgroundOpacity), range: 0.15...0.95)
            if appState.settings.translates {
                volumeRow
            }
        }
        .padding(16)
        .frame(width: 350)
        .preferredColorScheme(.dark)
    }

    private var playback: some View {
        HStack(spacing: 10) {
            Button {
                appState.toggle()
            } label: {
                Image(systemName: appState.isRunning ? "pause.fill" : "play.fill")
                    .font(.system(size: 15, weight: .bold))
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.plain)
            .help(appState.isRunning ? "Pause" : "Play")

            StatusDot(level: appState.statusLevel)

            Text(appState.outputLanguageName)
                .fontWeight(.semibold)
                .lineLimit(1)

            Spacer(minLength: 8)

            if appState.isRunning {
                WaveSoundBar(level: appState.audioLevel)
            }
        }
    }

    @ViewBuilder private var languageOptions: some View {
        switch appState.settings.activeProvider {
        case .gemini:
            if !appState.isProviderConfigured {
                Button("Add API key in Settings…") {
                    appState.settingsPage = .provider
                    appState.openSettingsWindow()
                }
            }
            if appState.settings.translates {
                MenuPickerRow(title: "Translate to", selection: appState.binding(\.targetLanguageCode)) {
                    ForEach(appState.availableLanguages) { language in
                        Text(language.name).tag(language.id)
                    }
                }
            }
        case .tinyASR:
            LocalModelRows(store: appState.localModels)
        }
    }

    private var volumeRow: some View {
        let isSilent = appState.settings.audioPlayerMuted || appState.settings.audioPlayerVolume == 0
        return HStack(spacing: 8) {
            Button {
                appState.updateSetting(\.audioPlayerMuted, to: !appState.settings.audioPlayerMuted)
            } label: {
                Image(systemName: isSilent ? "speaker.slash.fill" : "speaker.wave.2.fill")
                    .frame(width: 18)
            }
            .buttonStyle(.plain)
            .help(appState.settings.audioPlayerMuted ? "Unmute" : "Mute")
            Text("Volume")
            Spacer()
            Slider(value: appState.binding(\.audioPlayerVolume), in: 0...1)
                .disabled(appState.settings.audioPlayerMuted)
                .frame(width: 150)
        }
    }

    private func sliderRow(symbol: String, title: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .frame(width: 18)
            Text(title)
            Spacer()
            Slider(value: value, in: range)
                .frame(width: 150)
        }
    }
}
