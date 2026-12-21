import MusicAssistantKit
import SwiftUI

/// Focusable list of players overlaid on Now Playing; selecting a row switches
/// which player's Now Playing the app displays. Menu/Back dismisses.
struct PlayerPickerOverlay: View {
    let entries: [PlayerListEntry]
    let selectedPlayerId: String?
    let serverOrigin: URL
    let artworkLoader: ArtworkLoader
    let onSelect: (String) -> Void
    let onDismiss: () -> Void

    @FocusState private var focusedId: String?
    @State private var rowsHeight = CGFloat.infinity

    /// Tallest the list grows before it scrolls.
    private static let maxListHeight: CGFloat = 660

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            Text("Players")
                .font(.title3.bold())
                .foregroundStyle(.white.opacity(0.85))
            ScrollView {
                VStack(spacing: 14) {
                    ForEach(entries) { entry in
                        row(for: entry)
                    }
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
                    rowsHeight = $0
                }
            }
            .scrollClipDisabled()
            // The panel hugs a short list and scrolls a long one.
            .frame(height: min(rowsHeight, Self.maxListHeight))
        }
        .padding(44)
        .frame(width: 860)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 32))
        .defaultFocus($focusedId, selectedPlayerId ?? entries.first?.id)
        .onExitCommand {
            onDismiss()
        }
    }

    private func row(for entry: PlayerListEntry) -> some View {
        Button {
            onSelect(entry.playerId)
        } label: {
            HStack(spacing: 22) {
                PlayerPickerThumbnail(
                    entry: entry, origin: serverOrigin, artworkLoader: artworkLoader
                )
                VStack(alignment: .leading, spacing: 5) {
                    Text(entry.name)
                        .font(.system(size: 30, weight: .semibold))
                        .lineLimit(1)
                    if let line = entry.nowPlayingLine {
                        Text(line)
                            .font(.system(size: 23))
                            .opacity(0.6)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 20)
                if entry.playerId == selectedPlayerId {
                    Image(systemName: "checkmark")
                        .font(.system(size: 26, weight: .bold))
                }
            }
        }
        .buttonStyle(PlayerRowButtonStyle())
        .focused($focusedId, equals: entry.playerId)
    }
}

/// Artwork of what a player plays, dimmed under a pause glyph while paused; a
/// speaker glyph while it plays nothing.
private struct PlayerPickerThumbnail: View {
    let entry: PlayerListEntry
    let origin: URL
    let artworkLoader: ArtworkLoader

    private static let side: CGFloat = 64

    @State private var artwork: UIImage?

    private var artworkURL: URL? {
        entry.isActive ? entry.artworkURL(origin: origin, size: 160) : nil
    }

    var body: some View {
        ZStack {
            if let artwork, artworkURL != nil {
                Image(uiImage: artwork)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                if entry.playbackState == .paused {
                    Color.black.opacity(0.45)
                    Image(systemName: "pause.fill")
                        .font(.system(size: 24, weight: .bold))
                        .foregroundStyle(.white)
                }
            } else {
                RoundedRectangle(cornerRadius: 12)
                    .fill(.white.opacity(0.08))
                Image(systemName: glyph)
                    .font(.system(size: 28, weight: .medium))
            }
        }
        .frame(width: Self.side, height: Self.side)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .task(id: artworkURL) {
            await loadArtwork()
        }
    }

    private var glyph: String {
        switch entry.playbackState {
        case .playing: "speaker.wave.2.fill"
        case .paused: "pause.circle"
        case .idle, .unknown: "hifispeaker"
        }
    }

    private func loadArtwork() async {
        guard let url = artworkURL else {
            artwork = nil
            return
        }
        let image = await artworkLoader.image(for: url)
        if !Task.isCancelled {
            artwork = image
        }
    }
}

/// Wide list row that lifts to a light platter under focus.
private struct PlayerRowButtonStyle: ButtonStyle {
    @Environment(\.isFocused) private var isFocused

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(isFocused ? Color.black : .white.opacity(0.88))
            .padding(.horizontal, 28)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 18)
                    .fill(isFocused ? Color.white : .white.opacity(0.07))
            )
            .scaleEffect(isFocused ? 1.02 : 1)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.8), value: isFocused)
    }
}
