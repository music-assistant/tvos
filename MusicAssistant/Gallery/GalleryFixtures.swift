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

    /// The server the home screen reports as configured.
    static let configuredServer = ConfiguredServer(
        serverId: "3aeb2810c1b34a52", origin: origin, name: "Music Assistant (homeassistant)"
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
        /// The palette the server derives from the cover (`MediaItemPalette`
        /// fields as `[r, g, b]`); nil for one it has not resolved.
        var palette: [String: [Int]]?

        var artistLine: String { artists.joined(separator: ", ") }
        var imageProxyId: String { "gallery-\(id)" }
    }

    static let glassHorizon = Track(
        id: "glass-horizon", title: "Glass Horizon", artists: ["Aurora Vale"],
        album: "Night Transit", duration: 225,
        palette: [
            "background_dark": [60, 43, 94], "background_light": [206, 202, 215],
            "primary": [60, 43, 94], "accent": [220, 132, 115], "on_dark": [248, 197, 141],
            "on_light": [60, 43, 94],
        ]
    )
    static let paperSatellites = Track(
        id: "paper-satellites", title: "Paper Satellites", artists: ["The Quiet Hours"],
        album: "Low Orbit", duration: 198
    )
    static let copperCoast = Track(
        id: "copper-coast", title: "Copper Coast", artists: ["Mira Okafor"],
        album: "Saltwater Letters", duration: 251,
        palette: [
            "background_dark": [43, 87, 78], "background_light": [255, 255, 255],
            "primary": [66, 134, 120], "accent": [231, 134, 93], "on_dark": [248, 240, 224],
            "on_light": [63, 127, 114],
        ]
    )
    static let longDrive = Track(
        id: "long-drive",
        title: "The Longest Night Drive Through the City of a Thousand Lights "
            + "(Extended Instrumental Reprise)",
        artists: ["Northern Line Collective", "Ana Sofía Bergström", "The Midnight Strings Ensemble"],
        album: "Songs for Empty Highways (Deluxe Anniversary Edition, Remastered)",
        duration: 734,
        palette: [
            "background_dark": [10, 77, 96], "background_light": [183, 214, 223],
            "primary": [15, 119, 148], "accent": [133, 107, 224], "on_dark": [244, 225, 116],
            "on_light": [92, 35, 85],
        ]
    )
    static let harborFM = Track(
        id: "harbor-fm", title: "Harbor FM", artists: [], album: nil, duration: nil,
        mediaType: "radio",
        palette: [
            "background_dark": [96, 64, 31], "background_light": [255, 255, 255],
            "primary": [240, 160, 78], "accent": [64, 127, 115], "on_dark": [242, 235, 219],
            "on_light": [64, 127, 115],
        ]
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

    /// The address of the "Living Room" player.
    static let livingRoomAddress = "192.0.2.31"
    /// The device addresses of an Apple TV that is the "Living Room" player.
    static let livingRoomAddresses = Set([RoutableIPAddress(livingRoomAddress)!])

    /// The other players of the house, next to "Living Room".
    static var otherPlayers: [[String: Any]] {
        [
            player(id: "kitchen", name: "Kitchen", state: "paused", media: copperCoast),
            player(id: "office", name: "Office", state: "idle"),
            player(id: "patio", name: "Patio", state: "playing", media: neonTides),
            player(id: "bedroom", name: "Bedroom", state: "idle"),
            player(id: "tv-display", name: "TV Display", state: "idle", type: "display"),
        ]
    }

    /// The queues of the other players that play something.
    static func otherQueues() throws -> [String] {
        [
            try queue(
                id: "kitchen", state: "paused",
                current: queueItem(copperCoast, queueId: "kitchen", index: 0), elapsed: 40
            ),
            try queue(
                id: "patio", state: "playing",
                current: queueItem(neonTides, queueId: "patio", index: 2), elapsed: 12
            ),
        ]
    }

    // MARK: - Builders

    /// A QueueItem for `track` (music_assistant_models QueueItem); `extra`
    /// fills its `extra_attributes`.
    static func queueItem(
        _ track: Track, queueId: String, index: Int, streamTitle: String? = nil,
        streamArtist: String? = nil, extra: [String: Any] = [:]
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
            "extra_attributes": extra,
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

    /// A Player (music_assistant_models Player); `media` fills `current_media`,
    /// `address` the identifiers of an AirPlay device.
    static func player(
        id: String, name: String, state: String, media: Track? = nil, type: String = "player",
        features: [String] = ["pause", "seek", "next_previous", "volume_set"],
        address: String? = nil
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
                "palette": media.palette as Any, "duration": media.duration as Any,
            ]
        }
        if let address {
            player["device_info"] = [
                "model": "Apple TV 4K", "manufacturer": "Apple",
                "identifiers": ["ip_address": address, "airplay_id": "ap1234567890ab"],
            ]
        }
        return player
    }

    /// The entry the server lists for a player's own queue in its `source_list`,
    /// for a queue that has items and has not played to its end.
    static func queueSource(id: String) -> [String: Any] {
        [
            "id": id, "name": "Music Assistant Queue", "passive": false,
            "can_play_pause": true, "can_seek": true, "can_next_previous": true,
        ]
    }

    /// A player that plays `media` from an AirPlay stream of a phone rather than
    /// from its own queue, `elapsed` seconds in at `now`.
    static func externalSourcePlayer(
        id: String, name: String, media: Track, elapsed: Double, now: Date
    ) -> [String: Any] {
        var result = player(id: id, name: name, state: "playing", media: media)
        result["active_source"] = "airplay"
        result["source_list"] = [
            [
                "id": "airplay", "name": "AirPlay", "passive": true, "can_play_pause": true,
                "can_seek": false, "can_next_previous": true,
            ]
        ]
        if var current = result["current_media"] as? [String: Any] {
            current["elapsed_time"] = elapsed
            current["elapsed_time_last_updated"] = now.timeIntervalSince1970
            result["current_media"] = current
        }
        return result
    }

    /// A PlayerQueue (via the shared wire fixture) for `current`, `elapsed`
    /// seconds in when the scene is built, followed by `next`.
    static func queue(
        id: String, state: String, current: [String: Any]?, next: [String: Any]? = nil,
        elapsed: Double = 0, items: Int = 12, currentIndex: Int = 3, active: Bool = true
    ) throws -> String {
        WireFixtures.playerQueueJSON(
            queueId: id, state: state, elapsed: elapsed, elapsedTimeLastUpdated: nil,
            currentItem: try current.map(json), nextItem: try next.map(json), active: active,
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
    /// offsets from `now`. `extra` adds the game type's own config keys.
    static func quizState(
        phase: String, now: Date, players: [[String: Any]], round: [String: Any]? = nil,
        autoStartIn: Double? = nil, quizType: String = "guess_the_song",
        answerType: String = "multiple_choice", name: String? = "Friday Night Quiz",
        roundCount: Int = 8, joinURL: String? = quizJoinURL, preparing: Bool = false,
        awards: [[String: Any]]? = nil, extra: [String: Any] = ["suggestion_count": 4]
    ) throws -> QuizState {
        var state: [String: Any] = [
            "phase": phase, "name": name as Any, "quiz_type": quizType,
            "answer_type": answerType, "mode": "venue", "round_count": roundCount,
            "answer_duration": 30, "include_similar_music": true, "preparing": preparing,
            "auto_start_at": autoStartIn.map { now.timeIntervalSince1970 + $0 } as Any,
            "players": players, "current_round": round as Any,
        ]
        state.merge(extra) { _, new in new }
        if let joinURL { state["join_url"] = joinURL }
        if let awards { state["awards"] = awards }
        return try decode(QuizState.self, from: try json(state))
    }

    /// The address the quiz scenes' join QR codes encode.
    static let quizJoinURL = "http://192.0.2.10:8095/?join=K7MPQ2XRT9WB"

    /// Player names for the quiz scenes, in join order.
    static let quizNames = [
        "Alice", "Bob", "Charlie", "Dana", "Eve", "Frank", "Grace", "Hugo", "Iris", "Jonas",
        "Kim", "Lena",
    ]

    /// `count` distinct player names for a crowded game: `quizNames` first, then
    /// more names, repeated with a last initial once they run out.
    static func quizCrowd(_ count: Int) -> [String] {
        let more = [
            "Mats", "Nora", "Oscar", "Priya", "Quinn", "Ruben", "Sofia", "Timo", "Uma",
            "Grandma Josephine from across the street", "Victor", "Wendy", "Xander", "Yara",
            "Zoe", "Anouk", "Bram", "Chloé", "Daan", "Elif", "Finn", "Hanna", "Isaac", "Jasmijn",
            "Koen", "Lotte", "Milan", "Noah", "Olivia", "Pieter",
        ]
        let initials = ["", " B.", " D.", " K."]
        return (0..<count).map { index in
            guard index >= quizNames.count else { return quizNames[index] }
            let extra = index - quizNames.count
            return more[extra % more.count] + initials[extra / more.count]
        }
    }

    /// A public quiz player; `fields` adds the answer type's own progress and results.
    static func quizPlayer(
        _ name: String, score: Int, activeFromRound: Int = 0, fields: [String: Any] = [:]
    ) -> [String: Any] {
        var player: [String: Any] = [
            "name": name, "score": score, "ready": false, "active_from_round": activeFromRound,
        ]
        player.merge(fields) { _, new in new }
        return player
    }

    /// A multiple-choice player's progress and, with `pick`, their revealed answer.
    static func choiceFields(answered: Bool, pick: String? = nil, points: Int = 0) -> [String: Any] {
        var fields: [String: Any] = ["answered": answered]
        if let pick {
            fields["last_answer"] = ["suggestion_id": pick, "correct": points > 0, "points": points]
        }
        return fields
    }

    /// Round fields every game type shares; epoch times are offsets from `now`.
    static func quizRoundBase(
        now: Date, index: Int, deadlineIn: Double, autoAdvanceIn: Double? = nil,
        question: String? = nil
    ) -> [String: Any] {
        let epoch = now.timeIntervalSince1970
        return [
            "round_index": index, "started_at": epoch - (30 - deadlineIn),
            "deadline": epoch + deadlineIn, "question": question as Any,
            "auto_advance_at": autoAdvanceIn.map { epoch + $0 } as Any,
        ]
    }

    /// The fields a round gains at the reveal (server `_public_round`).
    static func quizRevealFields(
        now: Date, answerLabel: String, track: Track?, fastest: (String, Double)?,
        correct: Int, total: Int
    ) -> [String: Any] {
        let epoch = now.timeIntervalSince1970
        return [
            "answer_label": answerLabel,
            "track_uri": track.map { "library://track/\($0.id)" } as Any,
            "image_url": track.map { "/imageproxy/\($0.imageProxyId)?size=512" } as Any,
            "duration": track?.duration as Any, "audio_started_at": epoch - 29.6,
            "ended_at": epoch - 2,
            "fastest": fastest.map { ["name": $0.0, "seconds": $0.1] } as Any,
            "result": ["correct": correct, "total": total],
        ]
    }

    /// The guess-the-song options; option "s2" is right.
    static var songSuggestions: [[String: Any]] {
        [
            ["suggestion_id": "s1", "label": "Copper Coast"],
            ["suggestion_id": "s2", "label": "Glass Horizon"],
            ["suggestion_id": "s3", "label": "Paper Satellites"],
            ["suggestion_id": "s4", "label": "Velvet Static"],
        ]
    }

    /// A guess-the-song round; revealed, it adds the answer, artwork and results.
    static func quizRound(
        now: Date, index: Int = 3, deadlineIn: Double, revealed: Bool,
        autoAdvanceIn: Double? = nil, correct: Int = 0, total: Int = 0
    ) -> [String: Any] {
        var round = quizRoundBase(
            now: now, index: index, deadlineIn: deadlineIn, autoAdvanceIn: autoAdvanceIn
        )
        round["suggestions"] = songSuggestions
        if revealed {
            round["correct_suggestion_id"] = "s2"
            round.merge(
                quizRevealFields(
                    now: now, answerLabel: "Aurora Vale - Glass Horizon", track: glassHorizon,
                    fastest: correct > 0 ? ("Alice", 3.4) : nil, correct: correct, total: total
                )
            ) { _, new in new }
        }
        return round
    }

    /// A timeline entry for a gallery track.
    static func timelineEntry(_ track: Track, year: Int, anchor: Bool = false) -> [String: Any] {
        [
            "entry_id": track.id, "release_year": year, "title": track.title,
            "artist": track.artistLine, "track_uri": "library://track/\(track.id)",
            "image_url": "/imageproxy/\(track.imageProxyId)?size=512", "is_anchor": anchor,
        ]
    }

    static func decode<T: Decodable>(_ type: T.Type, from json: String) throws -> T {
        try JSONDecoder().decode(type, from: Data(json.utf8))
    }

    static func json(_ object: Any) throws -> String {
        String(decoding: try JSONSerialization.data(withJSONObject: object), as: UTF8.self)
    }
}
#endif
