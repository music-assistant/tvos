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

    /// Tallest the list grows before it scrolls.
    private static let maxListHeight: CGFloat = 660
    /// Room around the scrolling rows, so the focused row is not clipped as it grows.
    private static let focusRoom: CGFloat = 12

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            Text(
                "Players",
                comment: "Heading of the list of speakers. In Music Assistant a player is a speaker or other audio device."
            )
            .font(.title3.bold())
            .foregroundStyle(.white.opacity(0.85))
            .accessibilityAddTraits(.isHeader)
            // The panel hugs a short list and scrolls a long one.
            HeightCap(maxHeight: Self.maxListHeight) {
                ViewThatFits(in: .vertical) {
                    rows
                    ScrollView {
                        rows.padding(Self.focusRoom)
                    }
                    .padding(-Self.focusRoom)
                }
            }
        }
        .padding(44)
        .frame(width: 860)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 32))
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .defaultFocus($focusedId, selectedPlayerId ?? entries.first?.id)
        .onExitCommand {
            onDismiss()
        }
    }

    private var rows: some View {
        VStack(spacing: 14) {
            ForEach(entries) { entry in
                row(for: entry)
            }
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
                    PlayerNameLabel(entry: entry)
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
                ThisDeviceLabel(entry: entry)
                    .font(.system(size: 23, weight: .medium))
                    .opacity(0.6)
                    .fixedSize()
                if entry.playerId == selectedPlayerId {
                    Image(systemName: "checkmark")
                        .font(.system(size: 26, weight: .bold))
                }
            }
        }
        .buttonStyle(PlayerRowButtonStyle())
        .focused($focusedId, equals: entry.playerId)
        .accessibilityLabel(Text(verbatim: entry.accessibilityName))
        .accessibilityValue(Text(verbatim: entry.accessibilityStatus))
        .accessibilityAddTraits(entry.playerId == selectedPlayerId ? .isSelected : [])
    }
}

/// A player's name with the "+N" of its synced players, which stays visible when
/// the name is cut off.
struct PlayerNameLabel: View {
    let entry: PlayerListEntry

    var body: some View {
        HStack(spacing: 0) {
            Text(entry.name)
            if let suffix = entry.syncedPlayersSuffix {
                Text(verbatim: " \(suffix)")
                    .fixedSize()
            }
        }
    }
}

/// "This device" with an Apple TV icon for the player that is the Apple TV the app
/// runs on; nothing for any other player.
struct ThisDeviceLabel: View {
    let entry: PlayerListEntry

    var body: some View {
        if let label = entry.thisDeviceLabel {
            Label(label, systemImage: "appletv.fill")
        }
    }
}

/// Offers its content at most `maxHeight` and takes the height the content settles on.
private struct HeightCap: Layout {
    let maxHeight: CGFloat

    func sizeThatFits(
        proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) -> CGSize {
        let height = min(proposal.height ?? maxHeight, maxHeight)
        return subviews.first?.sizeThatFits(
            ProposedViewSize(width: proposal.width, height: height)
        ) ?? .zero
    }

    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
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
