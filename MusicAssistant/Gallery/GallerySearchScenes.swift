#if DEBUG
import Foundation
import MusicAssistantKit

/// The search screen's gallery scenes: canned answers of the imaginary server.
extension GalleryScene {
    /// `home` with the search screen in this scene's state.
    @MainActor
    func searchState(home state: GalleryState) throws -> GalleryState {
        guard let search = state.home?.search else { return state }
        switch self {
        case .searchSearching:
            search.showGallery(text: "night", state: .searching)
        case .searchResults, .searchNotThisDevice, .searchPlayers, .searchStarting,
            .searchCannotPlay:
            let shelves = SearchShelf.shelves(of: try GalleryFixtures.searchResults())
            search.showGallery(text: "night", state: .results(shelves))
            if self == .searchStarting || self == .searchCannotPlay, let item = shelves.first?.items.first {
                search.start(item)
                if self == .searchCannotPlay { search.finishStarting(failed: true) }
            }
        case .searchNothingFound:
            search.showGallery(text: "nighttt", state: .nothingFound)
        case .searchFailed:
            search.showGallery(text: "night", state: .failed)
        default:
            break
        }
        return state
    }
}

extension GalleryFixtures {
    /// An answer to `music/search` with every kind of result. Library items come
    /// in full with their images in `metadata`, a provider's item may come short
    /// with one `image`.
    static func searchResults() throws -> SearchResults {
        let tracks: [[String: Any]] = [
            searchItem("track", "night-transit", "Night Transit", artists: ["Aurora Vale"]),
            searchItem("track", "long-drive", longDrive.title, artists: longDrive.artists),
            searchItem(
                "track", "midnight-static", "Midnight Static", version: "Live at the Harbor Hall",
                artists: ["Kai Moreno"]
            ),
            searchItem("track", "night-ferry", "Night Ferry", artists: ["Mira Okafor"], cover: false),
            searchItem("track", "nightlight", "Nightlight", artists: ["Selma Rhodes", "Ivo Brandt"]),
            searchItem("track", "last-night", "Last Night in Lisbon", artists: ["The Quiet Hours"]),
        ]
        let artists: [[String: Any]] = [
            searchItem("artist", "night-owls", "The Night Owls"),
            searchItem("artist", "midnight-strings", "The Midnight Strings Ensemble"),
            searchItem("artist", "nightingale", "Nightingale", cover: false),
            searchItem("artist", "good-night-ada", "Good Night, Ada"),
        ]
        let albums: [[String: Any]] = [
            searchItem("album", "night-transit-album", "Night Transit", artists: ["Aurora Vale"]),
            searchItem(
                "album", "songs-for-the-night", "Songs for the Night",
                version: "Deluxe Anniversary Edition", artists: ["Northern Line Collective"]
            ),
            searchItem("album", "nightfall", "Nightfall", artists: ["Juno & The Lanterns"]),
        ]
        let playlists: [[String: Any]] = [
            searchItem("playlist", "saturday-night", "Saturday Night"),
            searchItem("playlist", "night-drive", "Night Drive"),
        ]
        let radio: [[String: Any]] = [
            searchItem("radio", "night-fm", "Night FM"),
            searchItem("radio", "harbor-fm", "Harbor FM Late Night"),
        ]
        return try decode(
            SearchResults.self,
            from: try json([
                "tracks": tracks, "artists": artists, "albums": albums, "playlists": playlists,
                "radio": radio, "genres": [Any](), "audiobooks": [Any](), "podcasts": [Any](),
                "sound_effects": [Any](),
            ])
        )
    }

    private static func searchItem(
        _ mediaType: String, _ id: String, _ name: String, version: String = "",
        artists: [String]? = nil, cover: Bool = true
    ) -> [String: Any] {
        let image: [String: Any] = [
            "type": "thumb", "path": "https://images.example.com/\(id).jpg",
            "provider": "spotify", "remotely_accessible": true, "proxy_id": "gallery-\(id)",
        ]
        var item: [String: Any] = [
            "item_id": id, "provider": "library", "name": name, "version": version,
            "sort_name": name.lowercased(), "uri": "library://\(mediaType)/\(id)",
            "media_type": mediaType, "is_playable": true, "external_ids": [Any](),
            "metadata": ["images": cover ? [image] as Any : NSNull()], "favorite": false,
        ]
        if let artists {
            item["artists"] = artists.enumerated().map { offset, name in
                [
                    "item_id": "\(id)-artist-\(offset)", "provider": "library", "name": name,
                    "version": "", "uri": "library://artist/\(id)-artist-\(offset)",
                    "media_type": "artist", "image": NSNull(),
                ]
            }
        }
        return item
    }
}
#endif
