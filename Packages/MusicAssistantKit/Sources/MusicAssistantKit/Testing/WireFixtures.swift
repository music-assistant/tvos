import Foundation

/// Hand-written wire fixtures mirroring the Python models' serialization
/// (music_assistant_models), including alias/legacy keys and unknown fields.
/// Shared by package tests, app tests and previews.
public enum WireFixtures {
    /// A ServerInfoMessage as served by `GET /info` and the websocket greeting.
    public static let serverInfoJSON = """
        {"server_id":"3aeb2810c1b34a52","server_version":"2.14.0","schema_version":38,\
        "min_supported_schema_version":28,\
        "base_url":"http://192.168.1.10:8095","homeassistant_addon":false,\
        "onboard_done":true,"name":"Music Assistant","status":"running",\
        "internal_url":"http://192.168.1.10:8095","external_url":null,\
        "has_remote_access":false}
        """

    /// A successful `auth` command result.
    public static let authSuccessResultJSON = """
        {"message_id":"1","result":{"authenticated":true,\
        "user":{"user_id":"u1","username":"marcel","role":"admin",\
        "display_name":"Marcel","enabled":true,"created_at":"2026-01-01T00:00:00",\
        "player_filter":[]}},"partial":false}
        """

    /// An ErrorResultMessage for an invalid token (error_code 23).
    public static let invalidTokenErrorJSON = """
        {"message_id":"2","error_code":23,"details":"Invalid or expired token",\
        "translation_key":"invalid_token","translation_args":[],"translation_owner":null}
        """

    /// A MediaItemImage with an opaque imageproxy id.
    public static let mediaItemImageJSON = """
        {"type":"thumb","path":"https://images.example.com/album.jpg",\
        "provider":"spotify","remotely_accessible":true,\
        "proxy_id":"aa11bb22cc33dd44ee55ff6600112233aa11bb22cc33dd44ee55ff6600112233"}
        """

    /// A QueueItem with a full track media item, stream metadata and images.
    public static let queueItemJSON = """
        {"queue_id":"ap1234567890ab","queue_item_id":"qi1",\
        "name":"Artist One/Artist Two - Song Title","duration":300,"sort_index":3,\
        "streamdetails":{"provider":"spotify","item_id":"track123",\
        "audio_format":{"content_type":"flac","sample_rate":44100},\
        "media_type":"track","stream_type":"http","duration":300,\
        "stream_metadata":{"title":"Live Title","artist":"Live Artist","album":null,\
        "image_url":"https://radio.example.com/live.jpg"},\
        "stream_title":"Live Artist - Live Title"},\
        "media_item":{"item_id":"123","provider":"library","name":"Song Title",\
        "version":"","sort_name":"song title","uri":"library://track/123",\
        "external_ids":[],"is_playable":true,"media_type":"track",\
        "provider_mappings":[{"item_id":"track123","provider_domain":"spotify",\
        "provider_instance":"spotify--inst1","available":true}],\
        "metadata":{"images":[{"type":"thumb",\
        "path":"https://images.example.com/track.jpg","provider":"spotify",\
        "remotely_accessible":true,\
        "proxy_id":"aa11bb22cc33dd44ee55ff6600112233aa11bb22cc33dd44ee55ff6600112233"}]},\
        "favorite":true,"position":null,"duration":300,\
        "artists":[{"item_id":"9","provider":"library","name":"Artist One",\
        "version":"","uri":"library://artist/9","media_type":"artist","image":null},\
        {"item_id":"10","provider":"library","name":"Artist Two","version":"",\
        "uri":"library://artist/10","media_type":"artist","image":null}],\
        "album":{"item_id":"55","provider":"library","name":"Album Name",\
        "version":"","uri":"library://album/55","media_type":"album",\
        "image":{"type":"thumb","path":"https://images.example.com/album.jpg",\
        "provider":"spotify","remotely_accessible":true,\
        "proxy_id":"bb22cc33dd44ee55ff6600112233aa11bb22cc33dd44ee55ff6600112233aa11"}}},\
        "image":{"type":"thumb","path":"https://images.example.com/album.jpg",\
        "provider":"spotify","remotely_accessible":true,\
        "proxy_id":"bb22cc33dd44ee55ff6600112233aa11bb22cc33dd44ee55ff6600112233aa11"},\
        "index":3,"available":true,"extra_attributes":{}}
        """

    /// A compact QueueItem for next-item slots (ItemMapping-shaped references).
    public static let nextQueueItemJSON = """
        {"queue_id":"ap1234567890ab","queue_item_id":"qi2",\
        "name":"Artist Three - Next Song","duration":210,\
        "media_item":{"item_id":"124","provider":"library","name":"Next Song",\
        "version":"","uri":"library://track/124","media_type":"track",\
        "duration":210,\
        "artists":[{"item_id":"11","provider":"library","name":"Artist Three",\
        "version":"","uri":"library://artist/11","media_type":"artist"}],\
        "album":{"item_id":"56","provider":"library","name":"Next Album",\
        "version":"","uri":"library://album/56","media_type":"album",\
        "image":{"type":"thumb","path":"https://images.example.com/next.jpg",\
        "provider":"spotify","remotely_accessible":true,\
        "proxy_id":"cc33dd44ee55ff6600112233aa11bb22cc33dd44ee55ff6600112233aa11bb22"}}},\
        "index":4,"available":true,"extra_attributes":{}}
        """

    /// A PlayerQueue as serialized by the server (including legacy mirror keys);
    /// a nil `elapsedTimeLastUpdated` is sent as `null`.
    public static func playerQueueJSON(
        queueId: String = "ap1234567890ab",
        state: String = "playing",
        elapsed: Double = 42.5,
        elapsedTimeLastUpdated: Double? = 1753221000.25,
        currentItem: String? = queueItemJSON,
        nextItem: String? = nil,
        active: Bool = true,
        items: Int = 25,
        currentIndex: Int = 3,
        playActionInProgress: Bool = false
    ) -> String {
        let item = currentItem ?? "null"
        let next = nextItem ?? "null"
        let extras = playActionInProgress ? #"{"play_action_in_progress":true}"# : "{}"
        return """
            {"queue_id":"\(queueId)","active":\(active),"display_name":"Living Room",\
            "available":true,"items":\(items),"shuffle_enabled":false,"repeat_mode":"off",\
            "crossfade_enabled":false,"autoplay_enabled":true,\
            "smart_fades_active":false,"smart_shuffle_active":false,\
            "current_index":\(currentIndex),"index_in_buffer":4,"elapsed_time":\(elapsed),\
            "elapsed_time_last_updated":\(elapsedTimeLastUpdated.map { "\($0)" } ?? "null"),\
            "playback_speed":1.0,\
            "state":"\(state)","current_item":\(item),"next_item":\(next),\
            "sources":[],"flow_mode":false,"resume_pos":0,"is_dynamic":false,\
            "extra_attributes":\(extras),"dont_stop_the_music_enabled":true,"radio_source":[]}
            """
    }

    /// A MediaItemPalette as the server resolves it for an artwork image.
    public static let mediaItemPaletteJSON = """
        {"background_dark":[60,43,94],"background_light":[206,202,215],\
        "primary":[60,43,94],"accent":[220,132,115],"on_dark":[248,197,141],\
        "on_light":[60,43,94]}
        """

    /// `activeSource` of a fixture player that plays its own queue.
    public static let ownQueueSource = "<own queue>"

    /// A Player as serialized by the server (including alias keys and
    /// deliberately unknown future fields).
    ///
    /// :param activeSource: The player's `active_source`: its own queue by
    ///   default, nil for `null`.
    /// :param activeGroup: The player's `active_group`, nil for `null`.
    /// :param syncedTo: The player's `synced_to`, nil for `null`.
    /// :param groupMembers: The player ids in the player's `group_members`.
    /// :param sourceList: Raw JSON array for the player's `source_list` (build
    ///   entries with `playerSourceJSON`); empty by default.
    /// :param currentMediaType: `media_type` for `current_media` — set to
    ///   `"radio"` to exercise the live-stream Stop behavior.
    /// :param hasCurrentMedia: False for a player that reports no `current_media`.
    /// :param palette: Raw JSON for the `palette` of `current_media`: a resolved
    ///   palette by default, `"null"` for one the server has not resolved.
    /// :param identifiers: Raw JSON for the `identifiers` of `device_info` (build
    ///   those of an AirPlay player with `airplayIdentifiersJSON`).
    public static func playerJSON(
        playerId: String = "ap1234567890ab",
        state: String = "playing",
        activeSource: String? = ownQueueSource,
        activeGroup: String? = nil,
        syncedTo: String? = nil,
        groupMembers: [String] = [],
        name: String = "Living Room",
        type: String = "player",
        available: Bool = true,
        hideInUI: Bool = false,
        supportedFeatures: [String] = ["pause", "volume_set", "some_future_feature"],
        sourceList: String = "[]",
        currentMediaType: String = "track",
        hasCurrentMedia: Bool = true,
        palette: String = mediaItemPaletteJSON,
        identifiers: String = #"{"mac_address":"12:34:56:78:90:AB"}"#
    ) -> String {
        let source =
            activeSource.map { "\"\($0 == ownQueueSource ? playerId : $0)\"" } ?? "null"
        let currentMedia = """
            {"uri":"library://track/123","media_type":"\(currentMediaType)",\
            "title":"Song Title","artist":"Artist One","album":"Album Name",\
            "image_url":"/imageproxy/cc33dd44?size=512","palette":\(palette),"duration":300,\
            "queue_item_id":"qi1","elapsed_time":12.5,\
            "elapsed_time_last_updated":1753221000.0}
            """
        let features = supportedFeatures.map { "\"\($0)\"" }.joined(separator: ",")
        let members = groupMembers.map { "\"\($0)\"" }.joined(separator: ",")
        return """
            {"player_id":"\(playerId)","provider":"airplay","type":"\(type)",\
            "name":"\(name)","available":\(available),\
            "device_info":{"model":"Apple TV 4K","manufacturer":"Apple",\
            "identifiers":\(identifiers)},\
            "supported_features":[\(features)],\
            "playback_state":"\(state)","elapsed_time":12.5,\
            "elapsed_time_last_updated":1753221000.0,"powered":true,\
            "volume_level":40,"volume_muted":false,"group_members":[\(members)],\
            "static_group_members":[],"can_group_with":[],\
            "synced_to":\(syncedTo.map { "\"\($0)\"" } ?? "null"),\
            "active_source":\(source),\
            "active_group":\(activeGroup.map { "\"\($0)\"" } ?? "null"),\
            "source_list":\(sourceList),\
            "current_media":\(hasCurrentMedia ? currentMedia : "null"),\
            "enabled":true,"hide_in_ui":\(hideInUI),\
            "icon":"mdi-speaker","powered_alias":true,"state":"\(state)",\
            "display_name":"\(name)","group_childs":[],\
            "some_future_field":{"nested":[1,2,3]}}
            """
    }

    /// The `identifiers` the server's AirPlay provider gives a player in its `device_info`.
    public static func airplayIdentifiersJSON(ipAddress: String) -> String {
        """
        {"mac_address":"12:34:56:78:90:AB","ip_address":"\(ipAddress)",\
        "airplay_id":"ap1234567890ab"}
        """
    }

    /// A PlayerSource entry for a player's `source_list`, with its capability
    /// flags (music_assistant_models PlayerSource).
    public static func playerSourceJSON(
        id: String,
        name: String = "Spotify",
        passive: Bool = false,
        canPlayPause: Bool = true,
        canSeek: Bool = true,
        canNextPrevious: Bool = true
    ) -> String {
        """
        {"id":"\(id)","name":"\(name)","passive":\(passive),\
        "can_play_pause":\(canPlayPause),"can_seek":\(canSeek),\
        "can_next_previous":\(canNextPrevious),"future_source_field":true}
        """
    }

    /// A QueueItem whose media item is itself a plugin AudioSource carrying its
    /// own capability flags (Spotify Connect, AirPlay receiver, Snapcast, …).
    public static func audioSourceQueueItemJSON(
        canPlayPause: Bool = true,
        canSeek: Bool = false,
        canNextPrevious: Bool = true
    ) -> String {
        """
        {"queue_id":"ap1234567890ab","queue_item_id":"qas1",\
        "name":"Spotify Connect","duration":null,\
        "media_item":{"item_id":"as1","provider":"spotify",\
        "name":"Spotify Connect","uri":"spotify://connect",\
        "media_type":"audio_source","can_play_pause":\(canPlayPause),\
        "can_seek":\(canSeek),"can_next_previous":\(canNextPrevious)},\
        "available":true}
        """
    }

    /// An EventMessage wrapper around arbitrary data JSON.
    public static func eventJSON(event: String, objectId: String, data: String) -> String {
        """
        {"event":"\(event)","object_id":"\(objectId)","data":\(data)}
        """
    }

    /// A `providers` command result listing one loaded instance per domain
    /// (music_assistant Provider.to_dict).
    public static func providersJSON(domains: [String]) -> String {
        let instances = domains.map { domain in
            """
            {"type":"plugin","domain":"\(domain)","name":"\(domain)",\
            "instance_id":"\(domain)--a1b2c3","supported_features":[],"available":true,\
            "is_streaming_provider":null,"supported_artist_types":[],\
            "lookup_key":"\(domain)--a1b2c3"}
            """
        }
        return "[\(instances.joined(separator: ","))]"
    }

    // MARK: - Music search

    /// A `music/search` result with full media items (artist, album, track,
    /// radio) and slim item mappings (second track, playlist).
    public static let searchResultsJSON = """
        {"artists":[{"item_id":"9","provider":"library","name":"Artist One","version":"",\
        "sort_name":"artist one","uri":"library://artist/9","external_ids":[],\
        "is_playable":true,"media_type":"artist",\
        "provider_mappings":[{"item_id":"ar9","provider_domain":"spotify",\
        "provider_instance":"spotify--inst1","available":true}],\
        "metadata":{"description":null,"images":[{"type":"fanart",\
        "path":"https://images.example.com/fanart.jpg","provider":"spotify",\
        "remotely_accessible":true,"proxy_id":"fanart1"},{"type":"thumb",\
        "path":"https://images.example.com/artist.jpg","provider":"spotify",\
        "remotely_accessible":true,"proxy_id":"artist1"}]},\
        "favorite":true,"position":null,"date_added":null,"artist_type":"singer"}],\
        "albums":[{"item_id":"al1","provider":"spotify--inst1","name":"Album Name",\
        "version":"Deluxe Edition","sort_name":"album name",\
        "uri":"spotify--inst1://album/al1","external_ids":[["barcode","0123456789012"]],\
        "is_playable":true,"media_type":"album",\
        "provider_mappings":[{"item_id":"al1","provider_domain":"spotify",\
        "provider_instance":"spotify--inst1","available":true}],\
        "metadata":{"images":[{"type":"thumb",\
        "path":"https://images.example.com/album.jpg","provider":"spotify",\
        "remotely_accessible":true,"proxy_id":"album1"}]},\
        "favorite":null,"position":null,"date_added":null,"year":2024,\
        "artists":[{"item_id":"ar9","provider":"spotify--inst1","name":"Artist One",\
        "version":"","sort_name":"artist one","uri":"spotify--inst1://artist/ar9",\
        "external_ids":[],"is_playable":true,"media_type":"artist",\
        "translation_key":null,"available":true,"image":null,"year":null}],\
        "album_type":"album"}],\
        "genres":[],\
        "tracks":[{"item_id":"tr1","provider":"spotify--inst1","name":"Song Title",\
        "version":"Live","sort_name":"song title","uri":"spotify--inst1://track/tr1",\
        "external_ids":[],"is_playable":true,"media_type":"track",\
        "provider_mappings":[{"item_id":"tr1","provider_domain":"spotify",\
        "provider_instance":"spotify--inst1","available":true}],\
        "metadata":{"images":null},\
        "favorite":null,"position":null,"date_added":null,"duration":300,\
        "artists":[{"item_id":"ar9","provider":"spotify--inst1","name":"Artist One",\
        "version":"","uri":"spotify--inst1://artist/ar9","media_type":"artist","image":null},\
        {"item_id":"ar10","provider":"spotify--inst1","name":"Artist Two","version":"",\
        "uri":"spotify--inst1://artist/ar10","media_type":"artist","image":null}],\
        "last_played":0,"album":{"item_id":"al1","provider":"spotify--inst1",\
        "name":"Album Name","version":"","uri":"spotify--inst1://album/al1",\
        "media_type":"album","available":true,"image":{"type":"thumb",\
        "path":"https://images.example.com/album.jpg","provider":"spotify",\
        "remotely_accessible":true,"proxy_id":"album1"},"year":2024},\
        "disc_number":1,"track_number":3,"audio_metadata":null},\
        {"item_id":"tr2","provider":"tidal--inst2","name":"Song Title Too","version":"",\
        "sort_name":"song title too","uri":"tidal--inst2://track/tr2","external_ids":[],\
        "is_playable":true,"media_type":"track","translation_key":null,"available":true,\
        "image":null,"year":null}],\
        "playlists":[{"item_id":"3","provider":"library","name":"Road Trip","version":"",\
        "sort_name":"road trip","uri":"library://playlist/3","external_ids":[],\
        "is_playable":true,"media_type":"playlist","translation_key":null,\
        "available":true,"image":{"type":"thumb","path":"collage/3.jpg",\
        "provider":"builtin","remotely_accessible":false,"proxy_id":"playlist1"},\
        "year":null}],\
        "radio":[{"item_id":"4","provider":"library","name":"Radio One","version":"",\
        "sort_name":"radio one","uri":"library://radio/4","external_ids":[],\
        "is_playable":true,"media_type":"radio","provider_mappings":[],\
        "metadata":{"images":[{"type":"thumb","path":"https://images.example.com/radio.png",\
        "provider":"tunein","remotely_accessible":true,"proxy_id":"radio1"}]},\
        "favorite":false,"position":null,"date_added":null,"duration":null}],\
        "audiobooks":[],"podcasts":[],"sound_effects":[]}
        """

    // MARK: - Party dashboard

    /// A PartyConfig payload as returned by the guest-safe `party/config` command.
    public static func partyConfigJSON(
        partyName: String = "Rooftop Party",
        qrText: String = "Scan to add songs",
        mode: String = "venue",
        showProgressBar: Bool = true,
        karaokeMode: Bool = false,
        enableSkipSong: Bool = false,
        skipVotesRequired: Int = 1
    ) -> String {
        """
        {"enable_rate_limiting":true,"enable_add_queue":true,"enable_boost":true,\
        "enable_skip_song":\(enableSkipSong),"add_queue_limit":10,\
        "add_queue_refill_minutes":15,"boost_limit":3,"boost_refill_minutes":30,\
        "skip_song_limit":2,"skip_song_refill_minutes":20,\
        "skip_votes_required":\(skipVotesRequired),"karaoke_mode":\(karaokeMode),\
        "highlight_ahead":true,"request_badge_color":"#2196F3",\
        "boost_badge_color":"#FF5722","anti_burn_in":true,\
        "party_name":"\(partyName)","qr_text":"\(qrText)","hide_back_button":false,\
        "show_progress_bar":\(showProgressBar),"prevent_duplicate_tracks":true,\
        "mode":"\(mode)"}
        """
    }

    /// A party queue item (`player_queues/items`) whose `extra_attributes`
    /// carry the party marks, as the party provider stores them.
    ///
    /// :param extraAttributes: Raw JSON object for `extra_attributes`.
    /// :param metadata: Raw JSON object for the media item's `metadata`.
    public static func partyQueueItemJSON(
        queueItemId: String = "qi7",
        index: Int = 7,
        title: String = "Guest Song",
        extraAttributes: String = #"{"party_guest":true}"#,
        metadata: String = #"{"images":[]}"#
    ) -> String {
        """
        {"queue_id":"ap1234567890ab","queue_item_id":"\(queueItemId)",\
        "name":"Guest Artist - \(title)","duration":187,"sort_index":\(index),\
        "streamdetails":null,\
        "media_item":{"item_id":"\(queueItemId)-track","provider":"spotify",\
        "name":"\(title)","version":"","uri":"spotify://track/\(queueItemId)",\
        "media_type":"track","duration":187,"metadata":\(metadata),\
        "artists":[{"item_id":"a1","provider":"spotify","name":"Guest Artist",\
        "version":"","uri":"spotify://artist/a1","media_type":"artist"}],\
        "album":null,"provider_mappings":[]},\
        "image":null,"index":\(index),"available":true,\
        "extra_attributes":\(extraAttributes)}
        """
    }

    // MARK: - Music Quiz dashboard

    /// A `music_quiz/info` metadata payload.
    public static func quizGameInfoJSON(
        phase: String = "lobby",
        name: String = "Friday Night Quiz",
        playerCount: Int = 2
    ) -> String {
        """
        {"name":"\(name)","quiz_type":"guess_the_song","answer_type":"multiple_choice",\
        "phase":"\(phase)","mode":"venue","player_count":\(playerCount),\
        "round_count":5,"auto_start_at":null,"suggestion_count":4}
        """
    }

    /// A multiple-choice public game state (server `_public_state`) for the
    /// given phase — the `music_quiz/public_state` result and, verbatim, the
    /// `game_updated` event payload. Carries the answer-type
    /// (`suggestion_count`) and quiz-type config keys the server merges in.
    /// Only Trivia rounds carry a `question`, so it defaults to null.
    public static func quizPublicStateJSON(
        phase: String = "answering",
        quizType: String = "guess_the_song",
        question: String? = nil
    ) -> String {
        let revealed = phase == "reveal" || phase == "finished"
        let questionJSON = question.map { "\"\($0)\"" } ?? "null"
        let quizConfig =
            quizType == "trivia"
            ? "\"include_similar_music\":true,\"language\":\"en\",\"play_reveal_audio\":true"
            : "\"include_similar_music\":true"
        let currentRound: String
        if phase == "lobby" {
            currentRound = "null"
        } else if revealed {
            currentRound = """
                {"round_index":2,"started_at":1753221000.0,"deadline":1753221030.0,\
                "auto_advance_at":1753221045.0,"question":\(questionJSON),\
                "suggestions":[{"suggestion_id":"s1","label":"Bohemian Rhapsody"},\
                {"suggestion_id":"s2","label":"We Will Rock You"},\
                {"suggestion_id":"s3","label":"Somebody to Love"},\
                {"suggestion_id":"s4","label":"Don't Stop Me Now"}],\
                "correct_suggestion_id":"s1","answer_label":"Bohemian Rhapsody",\
                "track_uri":"library://track/42","image_url":"/imageproxy/quiz42?size=512",\
                "duration":180.0,"ended_at":1753221030.0}
                """
        } else {
            currentRound = """
                {"round_index":2,"started_at":1753221000.0,"deadline":1753221030.0,\
                "auto_advance_at":null,"question":\(questionJSON),\
                "suggestions":[{"suggestion_id":"s1","label":"Bohemian Rhapsody"},\
                {"suggestion_id":"s2","label":"We Will Rock You"},\
                {"suggestion_id":"s3","label":"Somebody to Love"},\
                {"suggestion_id":"s4","label":"Don't Stop Me Now"}]}
                """
        }
        let players = quizPlayersJSON(revealed: revealed, answering: phase == "answering")
        return """
            {"phase":"\(phase)","name":"Friday Night Quiz","quiz_type":"\(quizType)",\
            "answer_type":"multiple_choice","mode":"venue","round_count":5,\
            "answer_duration":30,"auto_start_at":null,"suggestion_count":4,\
            \(quizConfig),\
            "players":\(players),"current_round":\(currentRound)}
            """
    }

    /// A Music Timeline public state (answer type `timeline`) for the given
    /// phase, shaped like the server's `_public_state`: the shared `timeline`,
    /// redacted `bonus_definitions`, per-player `placed`/bonus progress and, once
    /// revealed, the `revealed_entry` plus nested `last_answer` results.
    public static func quizTimelineStateJSON(phase: String = "answering") -> String {
        let revealed = phase == "reveal" || phase == "finished"
        let anchor = """
            {"entry_id":"e1","release_year":1975,"title":"Bohemian Rhapsody",\
            "artist":"Queen","track_uri":"library://track/1","image_url":null,"is_anchor":true}
            """
        let placedEntry = """
            {"entry_id":"e2","release_year":1999,"title":"Teardrop",\
            "artist":"Massive Attack","track_uri":"library://track/2",\
            "image_url":"/imageproxy/e2?size=512","is_anchor":false}
            """
        let current = """
            {"entry_id":"e3","release_year":1984,"title":"Smalltown Boy",\
            "artist":"Bronski Beat","track_uri":"library://track/3",\
            "image_url":"/imageproxy/e3?size=512","is_anchor":false}
            """
        let timeline = revealed ? "[\(anchor),\(current),\(placedEntry)]" : "[\(anchor),\(placedEntry)]"
        let revealFields =
            revealed
            ? """
            ,"revealed_entry":\(current),"answer_label":"Bronski Beat - Smalltown Boy",\
            "track_uri":"library://track/3","image_url":"/imageproxy/e3?size=512",\
            "duration":240.0,"audio_started_at":1753221000.4,"ended_at":1753221022.0,\
            "fastest":{"name":"Alice","seconds":6.2},"result":{"correct":1,"total":2}
            """ : ""
        let alice =
            revealed
            ? """
            ,"last_answer":{"placement":{"previous_entry_id":"e1","next_entry_id":"e2",\
            "correct":true,"points":1000},"artist":{"correct":true,"points":250}}
            """ : ""
        let bob =
            revealed
            ? """
            ,"last_answer":{"placement":{"previous_entry_id":"e2","next_entry_id":null,\
            "correct":false,"points":0}}
            """ : ""
        return """
            {"phase":"\(phase)","name":"Decades Night","quiz_type":"music_timeline",\
            "answer_type":"timeline","mode":"venue","round_count":6,"answer_duration":45,\
            "auto_start_at":null,"preparing":false,\
            "join_url":"http://mass.local:8095/?join=ABCDEFGH2345",\
            "artist_bonus_mode":"free_text","title_bonus_mode":"off","include_similar_music":false,\
            "players":[{"name":"Alice","score":2250,"ready":false,"active_from_round":0,\
            "answered":true,"placed":true,"artist_bonus_answered":true,\
            "title_bonus_answered":false\(alice)},\
            {"name":"Bob","score":800,"ready":false,"active_from_round":0,\
            "answered":\(revealed),"placed":true,"artist_bonus_answered":false,\
            "title_bonus_answered":false\(bob)}],\
            "current_round":{"round_index":1,"started_at":1753221000.0,\
            "deadline":1753221045.0,"auto_advance_at":null,"question":null,\
            "timeline":\(timeline),\
            "bonus_definitions":[{"bonus_type":"artist","mode":"free_text"}]\(revealFields)}}
            """
    }

    /// A Title Reveal public state (answer type `hint_text`) for the given phase,
    /// shaped like the server's `_public_state`: the title `mask` (hidden letters
    /// null), hint progress and per-player `solved_rank`; once revealed the full
    /// title plus `last_answer` results.
    public static func quizHintTextStateJSON(phase: String = "answering") -> String {
        let revealed = phase == "reveal" || phase == "finished"
        let mask =
            revealed
            ? #"["H","e","y"," ","J","u","d","e","!"]"#
            : #"["H",null,null," ",null,"u",null,null,"!"]"#
        let revealFields =
            revealed
            ? """
            ,"solution":"Hey Jude!","answer_label":"The Beatles - Hey Jude!",\
            "track_uri":"library://track/7","image_url":"/imageproxy/hj?size=512",\
            "duration":431.0,"audio_started_at":1753221000.3,"ended_at":1753221030.0,\
            "fastest":{"name":"Bob","seconds":11.4},"result":{"correct":1,"total":2}
            """ : ""
        let aliceAnswer = revealed ? #","last_answer":{"correct":false,"points":0}"# : ""
        let bobAnswer = revealed ? #","last_answer":{"correct":true,"points":905}"# : ""
        return """
            {"phase":"\(phase)","name":null,"quiz_type":"title_reveal",\
            "answer_type":"hint_text","mode":"remote","round_count":5,"answer_duration":30,\
            "auto_start_at":null,"preparing":false,"include_similar_music":false,\
            "hint_speed":"normal","typo_tolerance":"normal","artist_bonus_mode":"off",\
            "players":[{"name":"Alice","score":1200,"ready":false,"active_from_round":0,\
            "answered":false,"solved_rank":null\(aliceAnswer)},\
            {"name":"Bob","score":905,"ready":false,"active_from_round":0,\
            "answered":true,"solved_rank":1\(bobAnswer)}],\
            "current_round":{"round_index":0,"started_at":1753221000.0,\
            "deadline":1753221030.0,"auto_advance_at":null,"question":null,\
            "mask":\(mask),"revealed_count":2,"hint_count":5,"allowed_typos":1,\
            "artist_bonus":false\(revealFields)}}
            """
    }

    /// A finished guess-the-song public state with the round's `fastest` and
    /// `result`, per-player `stats` and the game's `awards` (one of an unknown kind).
    public static func quizFinishedStateJSON() -> String {
        let stats = #""stats":{"rounds_played":5,"rounds_correct":4,"fastest_seconds":2.1,"longest_streak":3}"#
        return """
            {"phase":"finished","name":"Friday Night Quiz","quiz_type":"guess_the_song",\
            "answer_type":"multiple_choice","mode":"venue","round_count":5,\
            "answer_duration":30,"auto_start_at":null,"preparing":false,\
            "join_url":"http://mass.local:8095/?join=ABCDEFGH2345","suggestion_count":4,\
            "include_similar_music":true,\
            "players":[{"name":"Alice","score":3400,"ready":false,"active_from_round":0,\
            "answered":true,"last_answer":{"suggestion_id":"s1","correct":true,"points":900},\
            \(stats)},\
            {"name":"Bob","score":2100,"ready":false,"active_from_round":0,\
            "answered":true,"last_answer":{"suggestion_id":"s2","correct":false,"points":0},\
            \(stats)}],\
            "current_round":{"round_index":4,"started_at":1753221000.0,\
            "deadline":1753221030.0,"auto_advance_at":null,"question":null,\
            "suggestions":[{"suggestion_id":"s1","label":"Bohemian Rhapsody"},\
            {"suggestion_id":"s2","label":"We Will Rock You"}],\
            "correct_suggestion_id":"s1","answer_label":"Queen - Bohemian Rhapsody",\
            "track_uri":"library://track/42","image_url":"/imageproxy/quiz42?size=512",\
            "duration":354.0,"audio_started_at":1753221000.5,"ended_at":1753221012.0,\
            "fastest":{"name":"Alice","seconds":2.14},"result":{"correct":1,"total":2}},\
            "awards":[{"kind":"fastest","names":["Alice"],"value":2.14},\
            {"kind":"most_correct","names":["Alice"],"value":4},\
            {"kind":"streak","names":["Alice","Bob"],"value":3},\
            {"kind":"closest_call","names":["Bob"],"value":0.8},\
            {"kind":"best_dancer","names":["Bob"],"value":1}]}
            """
    }

    /// A `PROVIDER_EVENT` carrying a `game_updated` payload for the given phase.
    public static func quizGameUpdatedEventJSON(
        phase: String = "answering",
        objectId: String = "music_quiz--abc123"
    ) -> String {
        eventJSON(
            event: "provider_event",
            objectId: objectId,
            data: "{\"event\":\"game_updated\",\"state\":\(quizPublicStateJSON(phase: phase))}"
        )
    }

    /// A `PROVIDER_EVENT` carrying a `game_removed` payload.
    public static func quizGameRemovedEventJSON(
        objectId: String = "music_quiz--abc123"
    ) -> String {
        eventJSON(
            event: "provider_event",
            objectId: objectId,
            data: "{\"event\":\"game_removed\"}"
        )
    }

    /// Two deterministic public players (Alice ahead of Bob) for quiz fixtures.
    private static func quizPlayersJSON(revealed: Bool, answering: Bool) -> String {
        let aliceAnswered = revealed || answering
        let aliceAnswer =
            revealed
            ? ",\"last_answer\":{\"suggestion_id\":\"s1\",\"correct\":true,\"points\":10}" : ""
        let bobAnswer =
            revealed
            ? ",\"last_answer\":{\"suggestion_id\":\"s3\",\"correct\":false,\"points\":0}" : ""
        return """
            [{"name":"Alice","score":30,"ready":true,"active_from_round":0,\
            "answered":\(aliceAnswered)\(aliceAnswer)},\
            {"name":"Bob","score":10,"ready":true,"active_from_round":0,\
            "answered":\(answering ? false : revealed)\(bobAnswer)}]
            """
    }
}
