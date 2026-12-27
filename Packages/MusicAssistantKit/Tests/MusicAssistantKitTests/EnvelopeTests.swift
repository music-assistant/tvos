import Foundation
import Testing

@testable import MusicAssistantKit

@Suite("Envelope classification and decoding")
struct EnvelopeTests {
    @Test("server info greeting decodes")
    func serverInfo() throws {
        guard case .serverInfo(let info) = IncomingMessage.parse(WireFixtures.serverInfoJSON) else {
            Issue.record("expected serverInfo")
            return
        }
        #expect(info.serverId == "3aeb2810c1b34a52")
        #expect(info.serverVersion == "2.14.0")
        #expect(info.schemaVersion == 38)
        #expect(info.minSupportedSchemaVersion == 28)
        #expect(info.name == "Music Assistant")
        #expect(info.internalURL == "http://192.168.1.10:8095")
    }

    @Test("success result decodes with correlation id")
    func successResult() {
        guard case .success(let messageId, let result, let partial, _) = IncomingMessage.parse(
            WireFixtures.authSuccessResultJSON
        ) else {
            Issue.record("expected success")
            return
        }
        #expect(messageId == "1")
        #expect(partial == false)
        #expect(result["authenticated"]?.boolValue == true)
        #expect(result["user"]?["username"]?.stringValue == "marcel")
    }

    @Test("error result decodes with server error code")
    func errorResult() {
        guard case .error(let messageId, let error) = IncomingMessage.parse(
            WireFixtures.invalidTokenErrorJSON
        ) else {
            Issue.record("expected error")
            return
        }
        #expect(messageId == "2")
        #expect(error.errorCode == MAApiError.Code.invalidToken)
        #expect(error.details == "Invalid or expired token")
    }

    @Test("integer message ids are tolerated")
    func integerMessageId() {
        let json = "{\"message_id\":42,\"result\":null}"
        guard case .success(let messageId, _, _, _) = IncomingMessage.parse(json) else {
            Issue.record("expected success")
            return
        }
        #expect(messageId == "42")
    }

    @Test("events decode; unknown event types map to .unknown")
    func events() {
        let known = WireFixtures.eventJSON(
            event: "queue_time_updated", objectId: "ap1", data: "184.203"
        )
        guard case .event(let event) = IncomingMessage.parse(known) else {
            Issue.record("expected event")
            return
        }
        #expect(event.event == .queueTimeUpdated)
        #expect(event.objectId == "ap1")
        #expect(event.data?.numberValue == 184.203)

        let future = WireFixtures.eventJSON(event: "brand_new_event", objectId: "x", data: "{}")
        guard case .event(let futureEvent) = IncomingMessage.parse(future) else {
            Issue.record("expected event")
            return
        }
        #expect(futureEvent.event == .unknown)
    }

    @Test("dashboard_sessions_updated is a first-class event type")
    func dashboardSessionsEvent() {
        let json = WireFixtures.eventJSON(
            event: "dashboard_sessions_updated",
            objectId: "airplay_ap1234567890ab",
            data: "[{\"dashboard_id\":\"airplay_ap1234567890ab\",\"name\":\"Apple TV\","
                + "\"dashboard\":\"now_playing\",\"player_id\":\"ap1\",\"extra\":true}]"
        )
        guard case .event(let event) = IncomingMessage.parse(json) else {
            Issue.record("expected event")
            return
        }
        #expect(event.event == .dashboardSessionsUpdated)
        let sessions: [DashboardSession]? = event.decodeData()
        #expect(sessions?.first?.dashboardId == "airplay_ap1234567890ab")
        #expect(sessions?.first?.type == "now_playing")
        #expect(sessions?.first?.playerId == "ap1")
    }

    @Test("providers_updated is a first-class event type")
    func providersUpdatedEvent() {
        let json = WireFixtures.eventJSON(event: "providers_updated", objectId: "", data: "[]")
        guard case .event(let event) = IncomingMessage.parse(json) else {
            Issue.record("expected an event")
            return
        }
        #expect(event.event == .providersUpdated)
    }

    @Test("a provider list decodes to its instances' domains")
    func providerInstances() throws {
        let json = WireFixtures.providersJSON(domains: ["party", "music_quiz"])
        let providers = try JSONDecoder().decode([ProviderInstance].self, from: Data(json.utf8))
        #expect(providers.map(\.domain) == ["party", "music_quiz"])
        #expect(providers.first?.instanceId == "party--a1b2c3")
    }

    @Test("unclassifiable payloads become .unknown, not a crash")
    func garbage() {
        guard case .unknown = IncomingMessage.parse("{\"foo\": 1}") else {
            Issue.record("expected unknown")
            return
        }
        guard case .unknown = IncomingMessage.parse("not json at all") else {
            Issue.record("expected unknown")
            return
        }
    }

    @Test("outgoing command envelope matches the wire contract")
    func commandEncoding() throws {
        let command = CommandMessage(
            messageId: "7", command: "players/all", args: ["return_unavailable": .bool(false)]
        )
        let data = try JSONEncoder().encode(command)
        let decoded = try JSONDecoder().decode(JSONValue.self, from: data)
        #expect(decoded["message_id"]?.stringValue == "7")
        #expect(decoded["command"]?.stringValue == "players/all")
        #expect(decoded["args"]?["return_unavailable"]?.boolValue == false)
    }
}

@Suite("Model decoding against Python-shaped fixtures")
struct ModelDecodingTests {
    @Test("Player decodes with tolerant unknowns and alias fallback")
    func player() throws {
        let data = try #require(WireFixtures.playerJSON().data(using: .utf8))
        let player = try JSONDecoder().decode(Player.self, from: data)
        #expect(player.playerId == "ap1234567890ab")
        #expect(player.name == "Living Room")
        #expect(player.available)
        #expect(player.playbackState == .playing)
        #expect(player.activeSource == "ap1234567890ab")
        #expect(player.currentMedia?.title == "Song Title")
        #expect(player.currentMedia?.imageURL == "/imageproxy/cc33dd44?size=512")
        #expect(player.currentMedia?.elapsedTime == 12.5)
        #expect(player.currentMedia?.elapsedTimeLastUpdated == 1_753_221_000.0)
    }

    @Test("current media carries the on_light colour of its palette")
    func mediaPalette() throws {
        let player = try decodePlayer(WireFixtures.playerJSON())
        #expect(
            player.currentMedia?.palette?.onLight == RGBColor(red: 60, green: 43, blue: 94)
        )
    }

    @Test("a missing or null palette decodes to none")
    func mediaWithoutPalette() throws {
        let null = try decodePlayer(WireFixtures.playerJSON(palette: "null"))
        #expect(null.currentMedia?.title == "Song Title")
        #expect(null.currentMedia?.palette == nil)
        let missing = try decodePlayer(
            WireFixtures.playerJSON(palette: "null")
                .replacingOccurrences(of: "\"palette\":null,", with: "")
        )
        #expect(missing.currentMedia?.title == "Song Title")
        #expect(missing.currentMedia?.palette == nil)
    }

    @Test(
        "a null or malformed colour or palette gives no colour, never a failed player",
        arguments: [
            #"{"on_light":null}"#, #"{"on_light":[60,43]}"#, #"{"on_light":[60,43,94,1]}"#,
            #"{"on_light":[60,43,256]}"#, #"{"on_light":[-1,43,94]}"#,
            #"{"on_light":[60.5,43,94]}"#, ##"{"on_light":"#3c2b5e"}"##, #"{}"#, #""dark""#,
            "[60,43,94]",
        ]
    )
    func malformedPalette(palette: String) throws {
        let player = try decodePlayer(WireFixtures.playerJSON(palette: palette))
        #expect(player.currentMedia?.title == "Song Title")
        #expect(player.currentMedia?.palette?.onLight == nil)
    }

    @Test("a colour encodes back to its wire triple")
    func colourRoundTrip() throws {
        let color = RGBColor(red: 1, green: 2, blue: 255)
        let data = try JSONEncoder().encode(color)
        #expect(String(decoding: data, as: UTF8.self) == "[1,2,255]")
        #expect(try JSONDecoder().decode(RGBColor.self, from: data) == color)
    }

    @Test("Player carries the identifiers of its device, and encodes them back")
    func deviceIdentifiers() throws {
        let player = try decodePlayer(
            WireFixtures.playerJSON(
                identifiers: WireFixtures.airplayIdentifiersJSON(ipAddress: "192.0.2.31")
            )
        )
        #expect(
            player.deviceIdentifiers == [
                "mac_address": "12:34:56:78:90:AB", "ip_address": "192.0.2.31",
                "airplay_id": "ap1234567890ab",
            ]
        )
        let copy = try JSONDecoder().decode(Player.self, from: JSONEncoder().encode(player))
        #expect(copy == player)
    }

    @Test(
        "missing or malformed identifiers are left out, never a failed player",
        arguments: [
            #"{}"#, "null", "[]", #""192.0.2.31""#, #"{"ip_address":null,"airplay_id":7}"#,
        ]
    )
    func malformedIdentifiers(identifiers: String) throws {
        let player = try decodePlayer(WireFixtures.playerJSON(identifiers: identifiers))
        #expect(player.name == "Living Room")
        #expect(player.deviceIdentifiers.isEmpty)
    }

    @Test("a player without device info has no identifiers", arguments: ["", #""device_info":null,"#])
    func noDeviceInfo(deviceInfo: String) throws {
        let json = #"{"player_id":"p",\#(deviceInfo)"available":true}"#
        #expect(try decodePlayer(json).deviceIdentifiers.isEmpty)
    }

    @Test("Player falls back to the legacy state alias")
    func playerLegacyState() throws {
        var json = WireFixtures.playerJSON()
        json = json.replacingOccurrences(of: "\"playback_state\":\"playing\",", with: "")
        let data = try #require(json.data(using: .utf8))
        let player = try JSONDecoder().decode(Player.self, from: data)
        #expect(player.playbackState == .playing)
    }

    @Test("unknown playback state decodes to .unknown")
    func unknownPlaybackState() throws {
        let json = WireFixtures.playerJSON(state: "warming_up")
        let data = try #require(json.data(using: .utf8))
        let player = try JSONDecoder().decode(Player.self, from: data)
        #expect(player.playbackState == .unknown)
    }

    @Test("PlayerQueue decodes with current item, anchor fields and speed")
    func playerQueue() throws {
        let data = try #require(WireFixtures.playerQueueJSON().data(using: .utf8))
        let queue = try JSONDecoder().decode(PlayerQueue.self, from: data)
        #expect(queue.queueId == "ap1234567890ab")
        #expect(queue.state == .playing)
        #expect(queue.elapsedTime == 42.5)
        #expect(queue.elapsedTimeLastUpdated == 1753221000.25)
        #expect(queue.playbackSpeed == 1.0)
        #expect(queue.currentIndex == 3)
        #expect(queue.currentItem?.queueItemId == "qi1")
        #expect(queue.nextItem == nil)
        #expect(!queue.playActionInProgress)
    }

    @Test("PlayerQueue reads a play action in progress from its extra attributes")
    func playerQueuePlayAction() throws {
        let json = WireFixtures.playerQueueJSON(state: "idle", playActionInProgress: true)
        let queue = try JSONDecoder().decode(PlayerQueue.self, from: Data(json.utf8))
        #expect(queue.playActionInProgress)
        #expect(queue.state == .idle)
    }

    @Test("QueueItem exposes media item, artists, album and images")
    func queueItem() throws {
        let data = try #require(WireFixtures.queueItemJSON.data(using: .utf8))
        let item = try JSONDecoder().decode(QueueItem.self, from: data)
        #expect(item.queueItemId == "qi1")
        #expect(item.duration == 300)
        #expect(item.mediaItem?.name == "Song Title")
        #expect(item.mediaItem?.artistNames == "Artist One, Artist Two")
        #expect(item.mediaItem?.album?.name == "Album Name")
        #expect(item.image?.proxyId?.isEmpty == false)
        #expect(item.streamdetails?.streamMetadata?.title == "Live Title")
        #expect(item.streamdetails?.streamMetadata?.imageURL == "https://radio.example.com/live.jpg")
    }

    @Test("MediaItemImage decodes the proxy id")
    func mediaItemImage() throws {
        let data = try #require(WireFixtures.mediaItemImageJSON.data(using: .utf8))
        let image = try JSONDecoder().decode(MediaItemImage.self, from: data)
        #expect(image.type == .thumb)
        #expect(image.remotelyAccessible)
        #expect(image.proxyId?.count == 64)
    }

    @Test("websocket URL derives from the origin")
    func websocketURL() {
        #expect(
            MAWebSocketClient.websocketURL(origin: URL(string: "http://10.0.0.2:8095")!)?
                .absoluteString == "ws://10.0.0.2:8095/ws"
        )
        #expect(
            MAWebSocketClient.websocketURL(origin: URL(string: "https://ma.example.com/")!)?
                .absoluteString == "wss://ma.example.com/ws"
        )
    }

    private func decodePlayer(_ json: String) throws -> Player {
        try JSONDecoder().decode(Player.self, from: Data(json.utf8))
    }
}
