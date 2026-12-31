import SwiftUI
import AppKit
import Combine

struct CaptionView: View {
    @EnvironmentObject private var appState: AppState
    let onClose: () -> Void

    private var transcript: String {
        appState.subtitleText
    }

    var body: some View {
        VStack(spacing: 0) {
            controls
                .frame(height: Self.controlsHeight)
                .opacity(isHovered || showsControls ? 1 : 0)
                .animation(.easeInOut(duration: 0.2), value: isHovered || showsControls)
            caption
        }
        .contentShape(Rectangle())
        .onHover { hovering in
            isHovered = hovering
        }
        .ignoresSafeArea()
    }

    /// The buttons sit above the glass, so they never cover the text or narrow it.
    static let controlsHeight: CGFloat = 34

    private var controls: some View {
        HStack(spacing: 6) {
            CaptionControlsButton(isPresented: $showsControls)
            closeButton
            Spacer()
        }
        .padding(.horizontal, 6)
        .padding(.bottom, 6)
    }

    private var caption: some View {
        ZStack {
            background

            CaptionScrollTextView(
                text: transcript,
                settings: appState.settings
            )
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay {
            SubtitleResizeOverlay()
        }
        .padding(1)
    }

    @State private var isHovered = false
    @State private var showsControls = false

    @ViewBuilder private var background: some View {
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        if #available(macOS 26, *) {
            // Clear glass keeps the content behind it visible. The black layer is what the Transparency slider controls.
            shape
                .fill(.black.opacity(appState.settings.backgroundOpacity))
                .glassEffect(.clear, in: shape)
        } else {
            VisualEffectView(
                material: .hudWindow,
                blendingMode: .behindWindow,
                state: .active
            )
            .opacity(appState.settings.backgroundOpacity)
            .overlay(
                shape
                    .stroke(
                        LinearGradient(
                            stops: [
                                .init(color: .white.opacity(0.4), location: 0),
                                .init(color: .clear, location: 0.3),
                                .init(color: .white.opacity(0.1), location: 1)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
            )
            .shadow(color: .black.opacity(0.3), radius: 12, x: 0, y: 6)
        }
    }

    private var closeButton: some View {
        Button(action: onClose) {
            Image(systemName: "xmark")
                .font(.system(size: 12, weight: .bold))
                .frame(width: 28, height: 28)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(.black)
        .background(CaptionControlBackground())
        .help("Close subtitle screen and stop capture")
    }
}
