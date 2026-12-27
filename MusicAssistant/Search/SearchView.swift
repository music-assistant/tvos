import MusicAssistantKit
import SwiftUI

/// Search for music with the system's search field, which also takes dictation, and
/// play a result on the player shown above the results.
struct SearchView: View {
    @Environment(AppState.self) private var appState
    @Bindable var search: SearchModel
    let origin: URL

    /// Lines the content up with the system's search field.
    private static let inset: CGFloat = 24

    @State private var choosingPlayer = false
    @FocusState private var focusedItem: SearchItem.ID?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                if let player = appState.searchPlayer {
                    playerButton(player)
                    content(player: player)
                } else {
                    SearchMessage(
                        systemImage: "hifispeaker", title: Text("No players yet"),
                        detail: Text(
                            "Add a player in Music Assistant to play what you find.",
                            comment: "On the search screen when the server has no players. A player is a speaker or other audio device."
                        )
                    )
                }
            }
            .padding(Self.inset)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .scrollClipDisabled()
        .searchable(
            text: $search.text,
            prompt: Text(
                "Search for music", comment: "Shown in the empty search field of the search screen."
            )
        )
        .autocorrectionDisabled()
        .dashboardBackground { HomeBackdrop() }
        .defaultFocus($focusedItem, search.lastStarted)
        .fullScreenCover(isPresented: $choosingPlayer) { playerPicker }
        #if DEBUG
        .task {
            // A cover only presents once the screen is on display.
            guard GalleryScene.launched == .searchPlayers else { return }
            try? await Task.sleep(for: .seconds(1))
            choosingPlayer = true
        }
        #endif
    }

    // MARK: - Player

    private func playerButton(_ player: PlayerListEntry) -> some View {
        Button {
            choosingPlayer = true
        } label: {
            HStack(spacing: 16) {
                Image(systemName: player.glyph)
                playsOn(player)
                    .lineLimit(1)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 20, weight: .semibold))
                    .opacity(0.6)
            }
            .font(.system(size: 26, weight: .semibold))
        }
        .accessibilityLabel(
            Text(
                "Player for search results",
                comment: "VoiceOver: name of the button that chooses the speaker search results play on."
            )
        )
        .accessibilityValue(Text(verbatim: player.accessibilityName))
        // Reachable from every key of the keyboard above it.
        .frame(maxWidth: .infinity, alignment: .leading)
        .focusSection()
    }

    private func playsOn(_ player: PlayerListEntry) -> Text {
        Text(
            "Plays on \(player.name)",
            comment: "On the search screen: the speaker that a search result plays on. Also the text of the button to choose another one. %@ is the name of the speaker."
        )
    }

    private var playerPicker: some View {
        PlayerPickerOverlay(
            entries: appState.home?.playerEntries ?? [],
            selectedPlayerId: appState.searchPlayer?.playerId,
            serverOrigin: origin,
            artworkLoader: appState.artworkLoader,
            onSelect: {
                appState.chooseSearchPlayer($0)
                choosingPlayer = false
            },
            onDismiss: { choosingPlayer = false }
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .presentationBackground(.black.opacity(0.5))
    }

    // MARK: - Results

    @ViewBuilder
    private func content(player: PlayerListEntry) -> some View {
        switch search.state {
        case .idle:
            SearchMessage(
                systemImage: "mic",
                title: Text(
                    "What do you want to hear?",
                    comment: "On the search screen before anything was typed."
                ),
                detail: Text(
                    "Type a name, or hold the microphone button on the remote and say it.",
                    comment: "On the search screen before anything was typed: a name is e.g. of a song, an artist or a radio station. The remote is the one of the Apple TV."
                )
            )
        case .searching:
            SearchMessage(
                systemImage: nil,
                title: Text(
                    "Searching…", comment: "On the search screen while it looks for music."
                )
            )
        case .results(let shelves):
            ForEach(shelves) { shelf($0, player: player) }
        case .nothingFound:
            SearchMessage(
                systemImage: "magnifyingglass",
                title: Text(
                    "Nothing found", comment: "On the search screen: no music matches the text."
                ),
                detail: Text(
                    "Check the spelling or try another name.",
                    comment: "On the search screen, below \"Nothing found\"."
                )
            )
        case .failed:
            SearchMessage(
                systemImage: "wifi.exclamationmark",
                title: Text(
                    "The search didn’t work",
                    comment: "On the search screen: the server could not be reached or gave an error."
                ),
                detail: Text(
                    "Change the text to try again.",
                    comment: "On the search screen, below \"The search didn’t work\": the text is the one in the search field."
                )
            )
        }
    }

    private func shelf(_ shelf: SearchShelf, player: PlayerListEntry) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(shelf.kind.title)
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(.white.opacity(0.7))
                .accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 44) {
                    ForEach(shelf.items) { card($0, player: player) }
                }
                .padding(.vertical, 18)
            }
            .scrollClipDisabled()
            .focusSection()
        }
    }

    private func card(_ item: SearchItem, player: PlayerListEntry) -> some View {
        let playback = playback(of: item)
        return Button {
            appState.playSearchResult(item)
        } label: {
            SearchCard(
                item: item, playback: playback, player: focusedItem == item.id ? player : nil,
                origin: origin, artworkLoader: appState.artworkLoader
            )
        }
        .buttonStyle(.card)
        .focused($focusedItem, equals: item.id)
        .accessibilityLabel(Text(verbatim: item.title))
        .accessibilityValue(
            Text(
                verbatim: [playback?.message, item.accessibilityDescription]
                    .compactMap { $0 }.joined(separator: ", ")
            )
        )
        .accessibilityHint(playsOn(player))
    }

    private func playback(of item: SearchItem) -> SearchCard.Playback? {
        if search.starting == item { return .starting }
        return search.failedToStart == item ? .failed : nil
    }
}

/// A search result: its artwork, name and artists, the player it would play on and
/// what became of a click.
struct SearchCard: View {
    /// What became of a click on the card, until Now Playing shows.
    enum Playback {
        case starting, failed

        var message: String {
            switch self {
            case .starting:
                String(
                    localized: "Starting…",
                    comment: "On a search result that was clicked: the song, album or station is about to play."
                )
            case .failed:
                String(
                    localized: "Can’t play this",
                    comment: "On a search result that was clicked: starting the song, album or station failed."
                )
            }
        }
    }

    let item: SearchItem
    let playback: Playback?
    /// The player to name on the card as the one a click plays on.
    let player: PlayerListEntry?
    let origin: URL
    let artworkLoader: ArtworkLoader

    static let width: CGFloat = 270

    @State private var artwork: UIImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            artworkView
                .frame(width: Self.width, height: Self.width)
                .overlay(alignment: .bottomLeading) { playerBadge }
                .overlay { playbackOverlay }
                .clipped()
            VStack(alignment: .leading, spacing: 4) {
                Text(item.title)
                    .font(.system(size: 27, weight: .semibold))
                    .lineLimit(2)
                if let artists = item.artists {
                    Text(artists)
                        .font(.system(size: 22))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .frame(width: Self.width, height: item.artists == nil ? 100 : 130, alignment: .topLeading)
        }
        .task(id: item) {
            guard let url = item.artworkURL(origin: origin, size: 512) else { return }
            artwork = await artworkLoader.image(for: url)
        }
    }

    @ViewBuilder
    private var artworkView: some View {
        if let artwork {
            Image(uiImage: artwork)
                .resizable()
                .aspectRatio(contentMode: .fill)
        } else {
            ZStack {
                LinearGradient(
                    colors: [.white.opacity(0.12), .white.opacity(0.04)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                Image(systemName: glyph)
                    .font(.system(size: 84, weight: .light))
                    .foregroundStyle(.white.opacity(0.28))
            }
        }
    }

    private var glyph: String {
        switch item.kind {
        case .tracks: "music.note"
        case .artists: "music.mic"
        case .albums: "square.stack"
        case .playlists: "music.note.list"
        case .radio: "antenna.radiowaves.left.and.right"
        }
    }

    @ViewBuilder
    private var playerBadge: some View {
        if let player, playback == nil {
            Label(player.name, systemImage: player.glyph)
                .lineLimit(1)
                .modifier(ArtworkBadge())
                .padding(14)
        }
    }

    @ViewBuilder
    private var playbackOverlay: some View {
        if let playback {
            VStack(spacing: 20) {
                switch playback {
                case .starting:
                    ProgressView()
                case .failed:
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 48))
                        .foregroundStyle(.orange)
                }
                Text(playback.message)
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
            }
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            // A plain color: a shape style would follow the card's rounded corners.
            .background { Color.black.opacity(0.6) }
        }
    }
}

extension PlayerListEntry {
    /// An Apple TV for this device, a speaker for any other player.
    fileprivate var glyph: String { isThisDevice ? "appletv.fill" : "hifispeaker.fill" }
}

/// Fills the search screen while it has no results to show. Without an image it
/// shows progress.
private struct SearchMessage: View {
    let systemImage: String?
    let title: Text
    var detail: Text?

    var body: some View {
        VStack(spacing: 18) {
            Group {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.system(size: 80, weight: .light))
                        .foregroundStyle(.white.opacity(0.4))
                } else {
                    ProgressView()
                }
            }
            .frame(height: 100)
            .accessibilityHidden(true)
            title
                .font(.system(size: 38, weight: .semibold))
                .foregroundStyle(.white.opacity(0.9))
            if let detail {
                detail
                    .font(.system(size: 28))
                    .foregroundStyle(.white.opacity(0.6))
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.top, 60)
        .accessibilityElement(children: .combine)
    }
}
