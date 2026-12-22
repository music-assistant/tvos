import Foundation
import Testing

import MusicAssistantKit

@testable import MusicAssistant

/// Answers party reads from canned server-format results and records each
/// command sent. A held command waits for `resume()` before it answers.
private actor CannedPartyServer: MACommandSending {
    private var results: [String: JSONValue]
    private(set) var sent: [(command: String, args: [String: JSONValue]?)] = []
    private var held: String?
    private var waiting: CheckedContinuation<Void, Never>?

    init(_ results: [String: String]) {
        self.results = results.mapValues {
            try! JSONDecoder().decode(JSONValue.self, from: Data($0.utf8))
        }
    }

    var commands: [String] { sent.map(\.command) }

    /// Whether a held command is waiting for `resume()`.
    var isHolding: Bool { waiting != nil }

    func set(_ command: String, _ json: String) {
        results[command] = try! JSONDecoder().decode(JSONValue.self, from: Data(json.utf8))
    }

    /// Make `command` fail from now on.
    func remove(_ command: String) {
        results[command] = nil
    }

    /// Make the next `command` wait until `resume()`.
    func hold(_ command: String) {
        held = command
    }

    func resume() {
        waiting?.resume()
        waiting = nil
    }

    func rawRequest(_ command: String, args: [String: JSONValue]?) async throws -> JSONValue {
        sent.append((command, args))
        if command == held {
            held = nil
            await withCheckedContinuation { waiting = $0 }
        }
        guard let result = results[command] else { throw MAClientError.notConnected }
        return result
    }
}

@MainActor
@Suite("Party dashboard sync")
struct PartyDashboardSyncTests {
    private func server(karaoke: Bool = false, partyPlayer: String = #""ap1234567890ab""#)
        -> CannedPartyServer
    {
        let items = (3...8).map { PartyFixtures.entryJSON($0) }.joined(separator: ",")
        return CannedPartyServer([
            "party/config": WireFixtures.partyConfigJSON(karaokeMode: karaoke),
            "party/url": #""http://party.example/join""#,
            "party/player": partyPlayer,
            "players/all": "[\(WireFixtures.playerJSON())]",
            "player_queues/all": "[\(PartyFixtures.queueJSON())]",
            "player_queues/items": "[\(items)]",
            "metadata/get_track_lyrics": #"["plain words","[00:01.00]Hello sunset"]"#,
        ])
    }

    @Test("A refresh loads config, player, playback and the queue slice")
    func refresh() async throws {
        let server = server()
        let model = PartyDashboardModel()
        await PartyDashboardSync.refresh(model, client: PartyDashboardClient(connection: server))

        #expect(await server.commands == [
            "party/config", "party/url", "party/player", "players/all", "player_queues/all",
            "player_queues/items",
        ])
        let slice = try #require(await server.sent.last?.args)
        #expect(slice["offset"] == .int(3) && slice["limit"] == .int(6))
        #expect(model.title == "Rooftop Party")
        #expect(model.qrContent == "http://party.example/join")
        #expect(model.playback?.playerId == PartyFixtures.queueId)
        #expect(model.queueWindow?.entries.count == 6)
        #expect(model.stack.count == 5)
        #expect(model.lyrics == .none)
    }

    @Test("A refresh anchors the playback at the server's measurement, on its clock")
    func refreshFollowsServerClock() async throws {
        let server = server(karaoke: true)
        let serverAhead = 45.0
        // Measured 6 s ago on the server's clock.
        let measured = Date().timeIntervalSince1970 + serverAhead - 6
        await server.set(
            "player_queues/all",
            "[\(WireFixtures.playerQueueJSON(elapsed: 42.5, elapsedTimeLastUpdated: measured))]"
        )
        let model = PartyDashboardModel()
        await PartyDashboardSync.refresh(
            model, client: PartyDashboardClient(connection: server)
        ) { serverAhead }
        let now = Date()
        let position = try #require(model.playback?.anchor?.elapsed(at: now))
        #expect(abs(position - (42.5 + now.timeIntervalSince1970 + serverAhead - measured)) < 0.5)
    }

    @Test("In karaoke mode a refresh leaves the lyrics as pending work for the next run")
    func karaokeLyrics() async throws {
        let server = server(karaoke: true)
        let model = PartyDashboardModel()
        let client = PartyDashboardClient(connection: server)
        await PartyDashboardSync.refresh(model, client: client)
        #expect(await server.commands.last == "player_queues/items")
        #expect(model.pendingWork == .lyrics)

        await PartyDashboardSync.run(model, client: client)
        guard case .loaded("qi5", .synced(let lyrics)) = model.lyrics else {
            Issue.record("Expected loaded lyrics, got \(model.lyrics)")
            return
        }
        #expect(lyrics.lines.map(\.text) == ["Hello sunset"])
    }

    @Test("In karaoke mode the next song's lyrics are looked up once after the current one's")
    func warmNextLyrics() async {
        let server = server(karaoke: true)
        let model = PartyDashboardModel()
        let client = PartyDashboardClient(connection: server)
        await PartyDashboardSync.refresh(model, client: client)
        await PartyDashboardSync.run(model, client: client)
        model.requestWork(.queue)
        await PartyDashboardSync.run(model, client: client)

        let lookups = await server.sent.filter { $0.command == "metadata/get_track_lyrics" }
        #expect(lookups.map { $0.args?["track"]?["item_id"]?.stringValue } == [
            "qi5-track", "qi6-track",
        ])
    }

    @Test("A failed lyrics lookup settles as no lyrics and is not retried")
    func failedLyricsLookup() async {
        let server = server(karaoke: true)
        await server.remove("metadata/get_track_lyrics")
        let model = PartyDashboardModel()
        let client = PartyDashboardClient(connection: server)
        await PartyDashboardSync.refresh(model, client: client)
        await PartyDashboardSync.run(model, client: client)

        #expect(model.lyrics == .loaded(itemId: "qi5", nil))
        model.apply(event: PartyFixtures.queueEvent(PartyFixtures.queueJSON()))
        #expect(!model.pendingWork.contains(.lyrics))
    }

    @Test("A playback snapshot answering after the party player changed is dropped")
    func snapshotForReplacedPlayer() async {
        let server = server()
        let model = PartyDashboardModel()
        let client = PartyDashboardClient(connection: server)
        let old = model.bindPlayback(playerId: PartyFixtures.queueId)
        model.requestWork(.playback)
        await server.hold("players/all")
        let run = Task { await PartyDashboardSync.run(model, client: client) }
        while await !server.isHolding { await Task.yield() }

        let new = model.bindPlayback(playerId: "patio")
        await server.resume()
        await run.value
        #expect(!old.hasSnapshot)
        #expect(!new.hasSnapshot)
        #expect(model.playback === new)
    }

    @Test("Queue events refetch only the queue slice")
    func queueOnly() async {
        let server = server()
        let model = PartyDashboardModel()
        let client = PartyDashboardClient(connection: server)
        await PartyDashboardSync.refresh(model, client: client)
        let before = await server.sent.count

        model.requestWork(.queue)
        await PartyDashboardSync.run(model, client: client)
        #expect(Array(await server.commands.dropFirst(before)) == ["player_queues/items"])
    }

    @Test("Nothing pending sends nothing")
    func idle() async {
        let server = server()
        let model = PartyDashboardModel()
        await PartyDashboardSync.run(model, client: PartyDashboardClient(connection: server))
        #expect(await server.sent.isEmpty)
    }

    @Test("A new party player is bound and snapshotted")
    func rebind() async {
        let server = server()
        let model = PartyDashboardModel()
        let client = PartyDashboardClient(connection: server)
        await PartyDashboardSync.refresh(model, client: client)
        let before = await server.sent.count

        await server.set("party/player", #""patio""#)
        model.requestWork(.partyPlayer)
        await PartyDashboardSync.run(model, client: client)
        #expect(model.playback?.playerId == "patio")
        #expect(Array(await server.commands.dropFirst(before)).starts(with: [
            "party/player", "players/all", "player_queues/all",
        ]))
    }

    @Test("An unchanged party player is not snapshotted again")
    func samePlayer() async {
        let server = server()
        let model = PartyDashboardModel()
        let client = PartyDashboardClient(connection: server)
        await PartyDashboardSync.refresh(model, client: client)
        let before = await server.sent.count

        model.requestWork(.partyPlayer)
        await PartyDashboardSync.run(model, client: client)
        #expect(Array(await server.commands.dropFirst(before)) == ["party/player"])
    }

    @Test("No party player unbinds playback")
    func noPlayer() async {
        let server = server()
        let model = PartyDashboardModel()
        let client = PartyDashboardClient(connection: server)
        await PartyDashboardSync.refresh(model, client: client)

        await server.set("party/player", "null")
        model.requestWork(.partyPlayer)
        await PartyDashboardSync.run(model, client: client)
        #expect(model.playback == nil)
        #expect(model.content == .empty)
    }
}
