#if DEBUG
import Foundation
import MusicAssistantKit

/// Wire-shaped canned data for the screen gallery. Everything is serialized as
/// the server would send it and decoded by the real wire models, so a model
/// change that breaks a fixture fails the gallery tests.
enum GalleryFixtures {
    /// Origin of the imaginary server every gallery scene talks to. A
    /// documentation address (RFC 5737), so nothing on a real network answers.
    static let origin = URL(string: "http://192.0.2.10:8095")!

    /// The server the idle screen reports as configured.
    static let configuredServer = ConfiguredServer(
        serverId: "3aeb2810c1b34a52", origin: origin, name: "Music Assistant"
    )

    /// A playable item: its id seeds the generated artwork.
    struct Track {
        let id: String
        let title: String
        let artists: [String]
        let album: String?
        /// Nil for a live stream without a known length.
        let duration: Double?
        var mediaType = "track"

        var artistLine: String { artists.joined(separator: ", ") }
        var imageProxyId: String { "gallery-\(id)" }
    }

    static let glassHorizon = Track(
        id: "glass-horizon", title: "Glass Horizon", artists: ["Aurora Vale"],
        album: "Night Transit", duration: 225
    )
    static let paperSatellites = Track(
        id: "paper-satellites", title: "Paper Satellites", artists: ["The Quiet Hours"],
        album: "Low Orbit", duration: 198
    )
    static let copperCoast = Track(
        id: "copper-coast", title: "Copper Coast", artists: ["Mira Okafor"],
        album: "Saltwater Letters", duration: 251
    )
    static let longDrive = Track(
        id: "long-drive",
        title: "The Longest Night Drive Through the City of a Thousand Lights "
            + "(Extended Instrumental Reprise)",
        artists: ["Northern Line Collective", "Ana Sofía Bergström", "The Midnight Strings Ensemble"],
        album: "Songs for Empty Highways (Deluxe Anniversary Edition, Remastered)",
        duration: 734
    )
    static let harborFM = Track(
        id: "harbor-fm", title: "Harbor FM", artists: [], album: nil, duration: nil,
        mediaType: "radio"
    )
    static let sunsetParade = Track(
        id: "sunset-parade", title: "Sunset Parade", artists: ["Juno & The Lanterns"],
        album: "Golden Hour", duration: 203
    )
    static let velvetStatic = Track(
        id: "velvet-static", title: "Velvet Static", artists: ["Kai Moreno"],
        album: "Signal Bloom", duration: 187
    )
    static let neonTides = Track(
        id: "neon-tides", title: "Neon Tides", artists: ["Selma Rhodes", "Ivo Brandt"],
        album: "Afterglow Sessions", duration: 242
    )

    // MARK: - Builders

    /// A QueueItem for `track` (music_assistant_models QueueItem).
    static func queueItem(
        _ track: Track, queueId: String, index: Int, streamTitle: String? = nil,
        streamArtist: String? = nil
    ) -> [String: Any] {
        let image: [String: Any] = [
            "type": "thumb", "path": "https://images.example.com/\(track.id).jpg",
            "provider": "library", "remotely_accessible": true, "proxy_id": track.imageProxyId,
        ]
        var mediaItem: [String: Any] = [
            "item_id": track.id, "provider": "library", "name": track.title, "version": "",
            "uri": "library://\(track.mediaType)/\(track.id)", "media_type": track.mediaType,
            "metadata": ["images": [image]],
            "artists": track.artists.enumerated().map { offset, name in
                [
                    "item_id": "\(track.id)-artist-\(offset)", "provider": "library",
                    "name": name, "media_type": "artist",
                ]
            },
        ]
        if let duration = track.duration { mediaItem["duration"] = duration }
        if let album = track.album {
            mediaItem["album"] = [
                "item_id": "\(track.id)-album", "provider": "library", "name": album,
                "media_type": "album", "image": image,
            ]
        }
        var item: [String: Any] = [
            "queue_id": queueId, "queue_item_id": "\(queueId)-\(index)",
            "name": ([track.artistLine, track.title].filter { !$0.isEmpty }).joined(separator: " - "),
            "media_item": mediaItem, "image": image, "index": index, "available": true,
        ]
        if let duration = track.duration { item["duration"] = duration }
        if streamTitle != nil || streamArtist != nil {
            item["streamdetails"] = [
                "provider": "library", "item_id": track.id, "media_type": track.mediaType,
                "stream_type": "icy",
                "stream_metadata": [
                    "title": streamTitle as Any, "artist": streamArtist as Any, "album": NSNull(),
                    "image_url": NSNull(),
                ],
            ]
        }
        return item
    }

    /// A Player (music_assistant_models Player); `media` fills `current_media`.
    static func player(
        id: String, name: String, state: String, media: Track? = nil, type: String = "player",
        features: [String] = ["pause", "seek", "next_previous", "volume_set"]
    ) -> [String: Any] {
        var player: [String: Any] = [
            "player_id": id, "provider": "airplay", "type": type, "name": name,
            "available": true, "supported_features": features, "playback_state": state,
            "active_source": id, "source_list": [Any](), "enabled": true, "hide_in_ui": false,
            "volume_level": 40, "powered": true, "group_members": [Any](),
        ]
        if let media {
            player["current_media"] = [
                "uri": "library://\(media.mediaType)/\(media.id)", "media_type": media.mediaType,
                "title": media.title, "artist": media.artistLine, "album": media.album as Any,
                "image_url": "/imageproxy/\(media.imageProxyId)?size=512",
                "duration": media.duration as Any,
            ]
        }
        return player
    }

    /// A PlayerQueue (via the shared wire fixture) for `current`, `elapsed`
    /// seconds in, followed by `next`.
    static func queue(
        id: String, state: String, current: [String: Any]?, next: [String: Any]? = nil,
        elapsed: Double = 0, items: Int = 12, currentIndex: Int = 3
    ) throws -> String {
        WireFixtures.playerQueueJSON(
            queueId: id, state: state, elapsed: elapsed,
            currentItem: try current.map(json), nextItem: try next.map(json),
            items: items, currentIndex: currentIndex
        )
    }

    /// Players and queues snapshot (`players/all`, `player_queues/all`).
    static func snapshot(
        players: [[String: Any]], queues: [String]
    ) throws -> (players: [Player], queues: [PlayerQueue]) {
        (
            try decode([Player].self, from: try json(players)),
            try decode([PlayerQueue].self, from: "[\(queues.joined(separator: ","))]")
        )
    }

    /// A public quiz state (`music_quiz/public_state`); epoch deadlines are
    /// offsets from `now`.
    static func quizState(
        phase: String, now: Date, players: [[String: Any]], round: [String: Any]? = nil,
        autoStartIn: Double? = nil
    ) throws -> QuizState {
        let state: [String: Any] = [
            "phase": phase, "name": "Friday Night Quiz", "quiz_type": "guess_the_song",
            "answer_type": "multiple_choice", "mode": "venue", "round_count": 8,
            "answer_duration": 30, "suggestion_count": 4, "include_similar_music": true,
            "auto_start_at": autoStartIn.map { now.timeIntervalSince1970 + $0 } as Any,
            "players": players, "current_round": round as Any,
        ]
        return try decode(QuizState.self, from: try json(state))
    }

    /// A public quiz player.
    static func quizPlayer(
        _ name: String, score: Int, answered: Bool? = nil, points: Int? = nil
    ) -> [String: Any] {
        var player: [String: Any] = [
            "name": name, "score": score, "ready": true, "active_from_round": 0,
        ]
        if let answered { player["answered"] = answered }
        if let points {
            player["last_answer"] = [
                "suggestion_id": points > 0 ? "s2" : "s4", "correct": points > 0,
                "points": points,
            ]
        }
        return player
    }

    /// A multiple-choice quiz round; epoch times are offsets from `now`.
    static func quizRound(
        now: Date, deadlineIn: Double, revealed: Bool, autoAdvanceIn: Double? = nil
    ) -> [String: Any] {
        let epoch = now.timeIntervalSince1970
        var round: [String: Any] = [
            "round_index": 3, "started_at": epoch - (30 - deadlineIn),
            "deadline": epoch + deadlineIn, "question": NSNull(),
            "suggestions": [
                ["suggestion_id": "s1", "label": "Copper Coast"],
                ["suggestion_id": "s2", "label": "Glass Horizon"],
                ["suggestion_id": "s3", "label": "Paper Satellites"],
                ["suggestion_id": "s4", "label": "Velvet Static"],
            ],
            "auto_advance_at": autoAdvanceIn.map { epoch + $0 } as Any,
        ]
        if revealed {
            round["correct_suggestion_id"] = "s2"
            round["answer_label"] = "Glass Horizon — Aurora Vale"
            round["track_uri"] = "library://track/\(glassHorizon.id)"
            round["image_url"] = "/imageproxy/\(glassHorizon.imageProxyId)?size=512"
            round["duration"] = glassHorizon.duration
            round["ended_at"] = epoch - 2
        }
        return round
    }

    static func decode<T: Decodable>(_ type: T.Type, from json: String) throws -> T {
        try JSONDecoder().decode(type, from: Data(json.utf8))
    }

    static func json(_ object: Any) throws -> String {
        String(decoding: try JSONSerialization.data(withJSONObject: object), as: UTF8.self)
    }
}
#endif
