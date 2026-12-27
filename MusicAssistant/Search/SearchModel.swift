import Foundation
import MusicAssistantKit

/// A search result that can be played.
struct SearchItem: Identifiable, Equatable {
    let uri: String
    let kind: SearchShelf.Kind
    private let item: MediaItemRef

    /// Nil for an entry without a uri, which cannot be played.
    init?(_ item: MediaItemRef, kind: SearchShelf.Kind) {
        guard let uri = item.uri, !uri.isEmpty else { return nil }
        self.uri = uri
        self.kind = kind
        self.item = item
    }

    var id: String { uri }

    /// The name, followed by the version when it has one: "Song Title (Live)".
    var title: String {
        let name = item.name ?? ""
        guard let version = item.version, !version.isEmpty else { return name }
        return "\(name) (\(version))"
    }

    /// The artists of a track or album, nil for any other kind.
    var artists: String? {
        switch kind {
        case .tracks, .albums: item.artistNames
        case .artists, .playlists, .radio: nil
        }
    }

    /// What VoiceOver says after the title: the artists and the kind of item.
    var accessibilityDescription: String {
        [artists, kind.itemName].compactMap { $0 }.joined(separator: ", ")
    }

    /// The artwork, resolved against the server origin.
    func artworkURL(origin: URL, size: Int) -> URL? {
        item.bestImage.flatMap { ImageURLBuilder.url(for: $0, origin: origin, size: size) }
    }
}

/// The search results of one kind.
struct SearchShelf: Identifiable, Equatable {
    /// The kinds of results, in the order of their shelves.
    enum Kind: CaseIterable {
        case tracks, artists, albums, playlists, radio

        /// The heading of the shelf.
        var title: String {
            switch self {
            case .tracks:
                String(localized: "Tracks", comment: "Heading above the songs that a search found.")
            case .artists:
                String(localized: "Artists", comment: "Heading above the artists that a search found.")
            case .albums:
                String(localized: "Albums", comment: "Heading above the albums that a search found.")
            case .playlists:
                String(
                    localized: "Playlists", comment: "Heading above the playlists that a search found."
                )
            case .radio:
                String(
                    localized: "Radio", comment: "Heading above the radio stations that a search found."
                )
            }
        }

        /// What VoiceOver calls one item of this kind.
        var itemName: String {
            switch self {
            case .tracks:
                String(localized: "Track", comment: "VoiceOver: this search result is a song.")
            case .artists:
                String(localized: "Artist", comment: "VoiceOver: this search result is an artist.")
            case .albums:
                String(localized: "Album", comment: "VoiceOver: this search result is an album.")
            case .playlists:
                String(localized: "Playlist", comment: "VoiceOver: this search result is a playlist.")
            case .radio:
                String(
                    localized: "Radio station",
                    comment: "VoiceOver: this search result is a radio station."
                )
            }
        }
    }

    let kind: Kind
    let items: [SearchItem]

    var id: Kind { kind }

    /// The shelves of a search answer: what can be played, without empty shelves.
    static func shelves(of results: SearchResults) -> [SearchShelf] {
        Kind.allCases.compactMap { kind in
            let entries =
                switch kind {
                case .tracks: results.tracks
                case .artists: results.artists
                case .albums: results.albums
                case .playlists: results.playlists
                case .radio: results.radio
                }
            let items = entries.compactMap { SearchItem($0, kind: kind) }
            return items.isEmpty ? nil : SearchShelf(kind: kind, items: items)
        }
    }
}

/// State of the search screen: the text, what it found and the result being
/// started. A search runs by itself shortly after the text last changed.
@MainActor
@Observable
final class SearchModel {
    enum State: Equatable {
        /// The text is too short to search for.
        case idle
        case searching
        case results([SearchShelf])
        case nothingFound
        case failed
    }

    /// Characters a text needs before it is searched for.
    static let minimumLength = 2
    /// The maximum number of results per kind.
    static let limit = 10
    /// How long the text must stay the same before it is searched for.
    static let delay: Duration = .milliseconds(800)

    var text = "" {
        didSet {
            if query != Self.query(in: oldValue) { textChanged() }
        }
    }
    private(set) var state: State = .idle
    /// The result that is being started, until its player's Now Playing shows.
    private(set) var starting: SearchItem?
    /// The result that could not be started, until something else is tried.
    private(set) var failedToStart: SearchItem?
    /// The uri of the result started last, to focus it on return from Now Playing.
    private(set) var lastStarted: String?

    @ObservationIgnored private var connection: (any MACommandSending)?
    @ObservationIgnored private var search: Task<Void, Never>?
    private let sleep: @Sendable (Duration) async throws -> Void

    init(
        sleep: @escaping @Sendable (Duration) async throws -> Void = {
            try await Task.sleep(for: $0)
        }
    ) {
        self.sleep = sleep
    }

    /// Set the connection the searches are sent over.
    func connect(to connection: any MACommandSending) {
        self.connection = connection
    }

    /// Forget the text, its results and what was started.
    func clear() {
        text = ""
        lastStarted = nil
        forgetStart()
    }

    /// Show `item` as being started.
    func start(_ item: SearchItem) {
        starting = item
        lastStarted = item.uri
        failedToStart = nil
    }

    /// Show that `starting` ended, `failed` when it could not be played.
    func finishStarting(failed: Bool) {
        failedToStart = failed ? starting : nil
        starting = nil
    }

    /// Forget the result being started and the one that could not be started.
    func forgetStart() {
        starting = nil
        failedToStart = nil
    }

    // MARK: - Private

    private var query: String { Self.query(in: text) }

    private static func query(in text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func textChanged() {
        search?.cancel()
        failedToStart = nil
        let query = query
        guard query.count >= Self.minimumLength else {
            state = .idle
            return
        }
        state = .searching
        search = Task { await run(query) }
    }

    private func run(_ query: String) async {
        do {
            try await sleep(Self.delay)
            guard let connection else { throw MAClientError.notConnected }
            let results = try await MusicSearchClient(connection: connection)
                .search(query, limit: Self.limit)
            // The text changed while waiting: its own search sets the state.
            guard !Task.isCancelled else { return }
            let shelves = SearchShelf.shelves(of: results)
            state = shelves.isEmpty ? .nothingFound : .results(shelves)
        } catch {
            guard !Task.isCancelled else { return }
            Log.dashboard.warning("Search failed: \(error)")
            state = .failed
        }
    }
}

#if DEBUG
extension SearchModel {
    /// Show a screen-gallery scene: `text` with `state`, without searching.
    func showGallery(text: String, state: State) {
        self.text = text
        search?.cancel()
        self.state = state
    }
}
#endif
