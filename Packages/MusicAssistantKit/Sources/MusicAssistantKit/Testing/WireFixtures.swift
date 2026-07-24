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

    /// A PlayerQueue as serialized by the server (including legacy mirror keys).
    public static func playerQueueJSON(
        queueId: String = "ap1234567890ab",
        state: String = "playing",
        elapsed: Double = 42.5,
        currentItem: String? = queueItemJSON,
        nextItem: String? = nil,
        active: Bool = true
    ) -> String {
        let item = currentItem ?? "null"
        let next = nextItem ?? "null"
        return """
            {"queue_id":"\(queueId)","active":\(active),"display_name":"Living Room",\
            "available":true,"items":25,"shuffle_enabled":false,"repeat_mode":"off",\
            "crossfade_enabled":false,"autoplay_enabled":true,\
            "smart_fades_active":false,"smart_shuffle_active":false,\
            "current_index":3,"index_in_buffer":4,"elapsed_time":\(elapsed),\
            "elapsed_time_last_updated":1753221000.25,"playback_speed":1.0,\
            "state":"\(state)","current_item":\(item),"next_item":\(next),\
            "sources":[],"flow_mode":false,"resume_pos":0,"is_dynamic":false,\
            "extra_attributes":{},"dont_stop_the_music_enabled":true,"radio_source":[]}
            """
    }

    /// A Player as serialized by the server (including alias keys and
    /// deliberately unknown future fields).
    public static func playerJSON(
        playerId: String = "ap1234567890ab",
        state: String = "playing",
        activeSource: String? = "ap1234567890ab",
        name: String = "Living Room",
        type: String = "player",
        available: Bool = true,
        hideInUI: Bool = false,
        supportedFeatures: [String] = ["pause", "volume_set", "some_future_feature"]
    ) -> String {
        let source = activeSource.map { "\"\($0)\"" } ?? "null"
        let features = supportedFeatures.map { "\"\($0)\"" }.joined(separator: ",")
        return """
            {"player_id":"\(playerId)","provider":"airplay","type":"\(type)",\
            "name":"\(name)","available":\(available),\
            "device_info":{"model":"Apple TV 4K","manufacturer":"Apple",\
            "identifiers":{"mac_address":"12:34:56:78:90:AB"}},\
            "supported_features":[\(features)],\
            "playback_state":"\(state)","elapsed_time":12.5,\
            "elapsed_time_last_updated":1753221000.0,"powered":true,\
            "volume_level":40,"volume_muted":false,"group_members":[],\
            "static_group_members":[],"can_group_with":[],"synced_to":null,\
            "active_source":\(source),"active_group":null,\
            "current_media":{"uri":"library://track/123","media_type":"track",\
            "title":"Song Title","artist":"Artist One","album":"Album Name",\
            "image_url":"/imageproxy/cc33dd44?size=512","duration":300,\
            "queue_item_id":"qi1"},"enabled":true,"hide_in_ui":\(hideInUI),\
            "icon":"mdi-speaker","powered_alias":true,"state":"\(state)",\
            "display_name":"\(name)","group_childs":[],\
            "some_future_field":{"nested":[1,2,3]}}
            """
    }

    /// An EventMessage wrapper around arbitrary data JSON.
    public static func eventJSON(event: String, objectId: String, data: String) -> String {
        """
        {"event":"\(event)","object_id":"\(objectId)","data":\(data)}
        """
    }
}
