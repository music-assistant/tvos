import Foundation
import Testing

import MusicAssistantKit

@testable import MusicAssistant

@MainActor
@Suite("Party dashboard state source")
struct PartyDashboardModelTests {
    let now = Date(timeIntervalSince1970: 1_753_221_000)

    private func decodeConfig(_ json: String) -> PartyConfig {
        try! JSONDecoder().decode(PartyConfig.self, from: Data(json.utf8))
    }

    private func decodePlayer(_ json: String) -> Player {
        try! JSONDecoder().decode(Player.self, from: Data(json.utf8))
    }

    private func decodeQueue(_ json: String) -> PlayerQueue {
        try! JSONDecoder().decode(PlayerQueue.self, from: Data(json.utf8))
    }

    @Test("config, join URL and QR content are applied from a snapshot")
    func configApplied() {
        let model = PartyDashboardModel()
        let joinURL = "http://192.168.1.10:8095/?dashboard=CODE&path=%2Fparty"
        model.applyConfig(decodeConfig(WireFixtures.partyConfigJSON()), joinURL: joinURL)
        #expect(model.hasConfig)
        #expect(model.title == "Rooftop Party")
        #expect(model.joinHint == "Scan to add songs")
        #expect(model.qrContent == joinURL)
        #expect(model.showsProgressBar)
    }

    @Test("a missing party name and hint fall back to defaults")
    func defaultsWhenUnset() {
        let model = PartyDashboardModel()
        model.applyConfig(
            decodeConfig(WireFixtures.partyConfigJSON(partyName: "", qrText: "")),
            joinURL: nil
        )
        #expect(model.title == "Party")
        #expect(model.joinHint == "Scan to join the party")
        #expect(model.qrContent == nil)
    }

    @Test("the lyrics position counts from when the server measured it, on its clock")
    func playbackFollowsServerClock() {
        let serverAhead = -45.0
        let model = PartyDashboardModel()
        model.bindPlayback(playerId: "ap1234567890ab").applySnapshot(
            players: [decodePlayer(WireFixtures.playerJSON())],
            queues: [decodeQueue(WireFixtures.playerQueueJSON())],
            now: now
        )
        // Measured 2 s before `now` on the server's clock.
        let queue = WireFixtures.playerQueueJSON(
            elapsed: 100, elapsedTimeLastUpdated: now.timeIntervalSince1970 + serverAhead - 2
        )
        model.apply(
            event: EventMessage(
                event: .queueUpdated, objectId: "ap1234567890ab",
                data: try! JSONDecoder().decode(JSONValue.self, from: Data(queue.utf8))
            ),
            now: now, serverOffset: serverAhead
        )
        #expect(model.playback?.anchor?.elapsed(at: now) == 102)
    }

    @Test("bound playback renders the party queue and reacts to updates")
    func playbackBinding() {
        let model = PartyDashboardModel()
        let playback = model.bindPlayback(playerId: "ap1234567890ab")
        playback.applySnapshot(
            players: [decodePlayer(WireFixtures.playerJSON())],
            queues: [decodeQueue(WireFixtures.playerQueueJSON())],
            now: now
        )
        #expect(model.playback?.presentation.kind == .playing)
        #expect(model.playback?.presentation.title == "Live Title")

        let later = now.addingTimeInterval(10)
        model.apply(
            event: EventMessage(
                event: .queueTimeUpdated, objectId: "ap1234567890ab", data: .double(120)
            ),
            now: later
        )
        #expect(model.playback?.anchor?.elapsed == 120)
        #expect(model.playback?.anchor?.capturedAt == later)
    }

    @Test("rebinding playback detaches the previous model")
    func rebindDetaches() {
        let model = PartyDashboardModel()
        let first = model.bindPlayback(playerId: "player-a")
        let second = model.bindPlayback(playerId: "player-b")
        #expect(first !== second)
        #expect(model.playback === second)
        #expect(model.playback?.playerId == "player-b")
    }
}

/// Party queue state built from wire fixtures: the party plays on
/// `ap1234567890ab`, whose queue is at index 5 of 14.
@MainActor
enum PartyFixtures {
    static let queueId = "ap1234567890ab"

    static func entryJSON(_ index: Int, extra: String = "{}") -> String {
        WireFixtures.partyQueueItemJSON(
            queueItemId: "qi\(index)", index: index, title: "Song \(index)",
            extraAttributes: extra
        )
    }

    static func entries(_ range: ClosedRange<Int>) -> [PartyQueueEntry] {
        range.map {
            try! JSONDecoder().decode(PartyQueueEntry.self, from: Data(entryJSON($0).utf8))
        }
    }

    static func queueJSON(
        currentIndex: Int = 5, state: String = "playing", queueId: String = queueId,
        empty: Bool = false
    ) -> String {
        WireFixtures.playerQueueJSON(
            queueId: queueId, state: state,
            currentItem: empty ? nil : entryJSON(currentIndex),
            nextItem: empty ? nil : entryJSON(currentIndex + 1),
            items: empty ? 0 : 14, currentIndex: empty ? 0 : currentIndex
        )
    }

    /// A party model bound to the party queue, snapshotted at `currentIndex`.
    static func model(
        config: String = WireFixtures.partyConfigJSON(), currentIndex: Int = 5,
        withPlayer: Bool = true, now: Date = Date(timeIntervalSince1970: 1_753_221_000)
    ) -> PartyDashboardModel {
        let model = PartyDashboardModel(burnInEpoch: now)
        model.applyConfig(
            try! JSONDecoder().decode(PartyConfig.self, from: Data(config.utf8)),
            joinURL: "http://192.168.1.10:8095/?dashboard=CODE&path=%2Fparty"
        )
        let player = try! JSONDecoder().decode(
            Player.self, from: Data(WireFixtures.playerJSON().utf8)
        )
        let queue = try! JSONDecoder().decode(
            PlayerQueue.self, from: Data(queueJSON(currentIndex: currentIndex).utf8)
        )
        model.bindPlayback(playerId: queueId)
            .applySnapshot(players: withPlayer ? [player] : [], queues: [queue], now: now)
        return model
    }

    static func applyWindow(_ model: PartyDashboardModel, _ range: ClosedRange<Int>) {
        model.applyQueueWindow(
            PartyQueueWindow(queueId: queueId, offset: range.lowerBound, entries: entries(range)),
            generation: model.beginQueueFetch()
        )
    }

    static func queueEvent(_ json: String, event: MAEventType = .queueUpdated) -> EventMessage {
        let data = try! JSONDecoder().decode(JSONValue.self, from: Data(json.utf8))
        let queueId = data["queue_id"]?.stringValue
        return EventMessage(event: event, objectId: queueId, data: data)
    }
}

@MainActor
@Suite("Party queue stack")
struct PartyQueueStackTests {
    @Test("the stack holds two songs before and after the current one")
    func stackRoles() {
        let model = PartyFixtures.model()
        PartyFixtures.applyWindow(model, 3...8)
        #expect(model.stack.map(\.id) == ["qi3", "qi4", "qi5", "qi6", "qi7"])
        #expect(
            model.stack.map(\.role)
                == [.previous(2), .previous(1), .current, .next(1), .next(2)]
        )
        #expect(model.content == .queue)
    }

    @Test("karaoke shows only the current and the next song")
    func karaokeStack() {
        let model = PartyFixtures.model(config: WireFixtures.partyConfigJSON(karaokeMode: true))
        PartyFixtures.applyWindow(model, 3...8)
        #expect(model.stack.map(\.id) == ["qi5", "qi6"])
    }

    @Test("near the start of the queue the stack has fewer played songs")
    func queueStart() {
        let model = PartyFixtures.model(currentIndex: 0)
        PartyFixtures.applyWindow(model, 0...5)
        #expect(model.stack.map(\.role) == [.current, .next(1), .next(2)])
    }

    @Test("before the slice arrives the snapshot's current and next song show")
    func snapshotFallback() {
        let model = PartyFixtures.model()
        #expect(model.stack.map(\.id) == ["qi5", "qi6"])
        #expect(model.stack.map(\.role) == [.current, .next(1)])
    }

    @Test("the current song keeps its party marks with the queue's live item")
    func currentKeepsMarks() throws {
        let model = PartyFixtures.model()
        let staleCurrent = WireFixtures.partyQueueItemJSON(
            queueItemId: "qi5", index: 5, title: "Stale title",
            extraAttributes: #"{"party_guest":true,"party_skip_votes":2}"#
        )
        let entries = PartyFixtures.entries(3...4) + [
            try JSONDecoder().decode(PartyQueueEntry.self, from: Data(staleCurrent.utf8))
        ]
        model.applyQueueWindow(
            PartyQueueWindow(queueId: PartyFixtures.queueId, offset: 3, entries: entries),
            generation: model.beginQueueFetch()
        )
        let current = try #require(model.currentEntry)
        #expect(current.isGuestRequest)
        #expect(current.skipVotes == 2)
        #expect(current.item.mediaItem?.name == "Song 5")
    }

    @Test("a slice for another queue or a slice without the current song is not used")
    func mismatchedSlice() {
        let model = PartyFixtures.model()
        model.applyQueueWindow(
            PartyQueueWindow(queueId: "other", offset: 3, entries: PartyFixtures.entries(3...8)),
            generation: model.beginQueueFetch()
        )
        #expect(model.stack.map(\.id) == ["qi5", "qi6"])
        PartyFixtures.applyWindow(model, 7...9)
        #expect(model.stack.map(\.id) == ["qi5", "qi6"])
    }

    @Test("a slice holding other songs at the same positions is not used")
    func replacedQueueSlice() throws {
        let model = PartyFixtures.model()
        let others = try (3...8).map { index in
            try JSONDecoder().decode(
                PartyQueueEntry.self,
                from: Data(
                    WireFixtures.partyQueueItemJSON(
                        queueItemId: "new\(index)", index: index, title: "New \(index)"
                    ).utf8
                )
            )
        }
        model.applyQueueWindow(
            PartyQueueWindow(queueId: PartyFixtures.queueId, offset: 3, entries: others),
            generation: model.beginQueueFetch()
        )
        #expect(model.stack.map(\.id) == ["qi5", "qi6"])
        #expect(model.currentEntry?.item.mediaItem?.name == "Song 5")
    }

    @Test("an older slice answering late does not replace a newer one")
    func staleSlice() {
        let model = PartyFixtures.model()
        let older = model.beginQueueFetch()
        PartyFixtures.applyWindow(model, 3...8)
        model.applyQueueWindow(
            PartyQueueWindow(queueId: PartyFixtures.queueId, offset: 0, entries: []),
            generation: older
        )
        #expect(model.queueWindow?.offset == 3)
    }

    @Test("an empty queue shows the empty state, a hidden player the unavailable state")
    func contentStates() {
        let empty = PartyDashboardModel()
        #expect(empty.content == .empty)
        let hidden = PartyFixtures.model(withPlayer: false)
        #expect(hidden.content == .playerUnavailable)
    }

    @Test("the slice request starts two songs before the current one")
    func sliceRequest() {
        #expect(PartyFixtures.model().queueSliceRequest?.offset == 3)
        #expect(PartyFixtures.model(currentIndex: 1).queueSliceRequest?.offset == 0)
        #expect(PartyFixtures.model().queueSliceRequest?.limit == 6)
        #expect(PartyDashboardModel().queueSliceRequest == nil)
    }
}

@MainActor
@Suite("Party display settings")
struct PartyDisplaySettingsTests {
    let now = Date(timeIntervalSince1970: 1_753_221_000)

    @Test("skip votes are counted only when voting is on and needs several votes")
    func skipVotesRequired() {
        #expect(PartyFixtures.model().skipVotesRequired == nil)
        let one = WireFixtures.partyConfigJSON(enableSkipSong: true, skipVotesRequired: 1)
        #expect(PartyFixtures.model(config: one).skipVotesRequired == nil)
        let three = WireFixtures.partyConfigJSON(enableSkipSong: true, skipVotesRequired: 3)
        #expect(PartyFixtures.model(config: three).skipVotesRequired == 3)
    }

    @Test("the sides swap every ten minutes with anti burn-in and a QR code")
    func burnInSwap() {
        let model = PartyFixtures.model(now: now)
        let interval = PartyDashboardModel.burnInSwapInterval
        #expect(!model.isSwapped(at: now))
        #expect(!model.isSwapped(at: now.addingTimeInterval(interval - 1)))
        #expect(model.isSwapped(at: now.addingTimeInterval(interval)))
        #expect(!model.isSwapped(at: now.addingTimeInterval(interval * 2)))

        let off = PartyFixtures.model(
            config: WireFixtures.partyConfigJSON().replacingOccurrences(
                of: #""anti_burn_in":true"#, with: #""anti_burn_in":false"#
            ),
            now: now
        )
        #expect(!off.isSwapped(at: now.addingTimeInterval(interval)))

        model.applyConfig(model.config!, joinURL: nil)
        #expect(!model.isSwapped(at: now.addingTimeInterval(interval)))
    }

    @Test("badge colours parse from hex and fall back when malformed")
    func badgeColours() {
        let rgb = PartyBadgeColor.rgb(hex: "#2D6A4F")
        #expect(rgb?.red == 45.0 / 255)
        #expect(rgb?.green == 106.0 / 255)
        #expect(rgb?.blue == 79.0 / 255)
        #expect(PartyBadgeColor.rgb(hex: "B55522") != nil)
        #expect(PartyBadgeColor.rgb(hex: "#12345") == nil)
        #expect(PartyBadgeColor.rgb(hex: "orange") == nil)
        #expect(PartyDashboardModel().requestBadgeHex == "#2196F3")
    }
}

@MainActor
@Suite("Party events")
struct PartyEventTests {
    @Test("saved party settings or a changed join address reload everything")
    func reloadEvents() {
        for type in [MAEventType.providersUpdated, .coreStateUpdated] {
            let model = PartyFixtures.model()
            model.apply(event: EventMessage(event: type))
            #expect(model.takePendingWork() == .reload)
            #expect(model.pendingWork.isEmpty)
        }
    }

    @Test("changed party queue items refetch the slice; other queues' items do not")
    func itemsUpdated() {
        let model = PartyFixtures.model()
        PartyFixtures.applyWindow(model, 3...8)
        model.apply(
            event: PartyFixtures.queueEvent(
                PartyFixtures.queueJSON(queueId: "kitchen"), event: .queueItemsUpdated
            )
        )
        #expect(model.pendingWork.isEmpty)
        model.apply(
            event: PartyFixtures.queueEvent(PartyFixtures.queueJSON(), event: .queueItemsUpdated)
        )
        #expect(model.pendingWork == .queue)
    }

    @Test("a queue update refetches the slice only when the current song moved")
    func currentMoved() {
        let model = PartyFixtures.model()
        PartyFixtures.applyWindow(model, 3...8)
        model.apply(event: PartyFixtures.queueEvent(PartyFixtures.queueJSON()))
        #expect(model.pendingWork.isEmpty)
        model.apply(event: PartyFixtures.queueEvent(PartyFixtures.queueJSON(currentIndex: 6)))
        #expect(model.pendingWork == .queue)
    }

    @Test("a queue update refetches the slice when another song sits at the current position")
    func currentReplaced() throws {
        let model = PartyFixtures.model()
        let other = try JSONDecoder().decode(
            PartyQueueEntry.self,
            from: Data(
                WireFixtures.partyQueueItemJSON(queueItemId: "new5", index: 5, title: "New").utf8
            )
        )
        model.applyQueueWindow(
            PartyQueueWindow(
                queueId: PartyFixtures.queueId, offset: 3,
                entries: PartyFixtures.entries(3...4) + [other] + PartyFixtures.entries(6...8)
            ),
            generation: model.beginQueueFetch()
        )
        model.apply(event: PartyFixtures.queueEvent(PartyFixtures.queueJSON()))
        #expect(model.pendingWork == .queue)
    }

    @Test("every update of another queue that plays checks the party player")
    func otherQueuePlaying() {
        let model = PartyFixtures.model()
        PartyFixtures.applyWindow(model, 3...8)
        let playing = PartyFixtures.queueEvent(PartyFixtures.queueJSON(queueId: "kitchen"))
        model.apply(event: playing)
        #expect(model.takePendingWork() == .partyPlayer)
        model.apply(event: playing)
        #expect(model.takePendingWork() == .partyPlayer)
        model.apply(
            event: PartyFixtures.queueEvent(
                PartyFixtures.queueJSON(state: "paused", queueId: "kitchen")
            )
        )
        #expect(model.pendingWork.isEmpty)
    }
}

@MainActor
@Suite("Party lyrics state")
struct PartyLyricsStateTests {
    @Test("lyrics are wanted for the current song in karaoke mode only")
    func wanted() {
        let plain = PartyFixtures.model()
        PartyFixtures.applyWindow(plain, 3...8)
        #expect(plain.entryNeedingLyrics == nil)

        let karaoke = PartyFixtures.model(config: WireFixtures.partyConfigJSON(karaokeMode: true))
        PartyFixtures.applyWindow(karaoke, 3...8)
        #expect(karaoke.entryNeedingLyrics?.id == "qi5")
        karaoke.beginLyricsLoad(itemId: "qi5")
        #expect(karaoke.entryNeedingLyrics == nil)
        karaoke.applyLyrics(TrackLyrics(synced: "[00:01.00]Hi"), itemId: "qi5")
        #expect(karaoke.entryNeedingLyrics == nil)
        guard case .loaded("qi5", .synced(let lyrics)) = karaoke.lyrics else {
            Issue.record("expected loaded lyrics")
            return
        }
        #expect(lyrics.lines.map(\.text) == ["Hi"])
    }

    @Test("a song change near the queue start asks for the new lyrics and hides the old ones")
    func songChangeAtQueueStart() {
        let model = PartyFixtures.model(
            config: WireFixtures.partyConfigJSON(karaokeMode: true), currentIndex: 0
        )
        PartyFixtures.applyWindow(model, 0...5)
        model.applyLyrics(TrackLyrics(synced: "[00:01.00]Hi"), itemId: "qi0")
        model.apply(event: PartyFixtures.queueEvent(PartyFixtures.queueJSON(currentIndex: 1)))
        #expect(model.currentEntry?.id == "qi1")
        #expect(model.pendingWork == .lyrics)
        #expect(model.currentLyrics == .none)
    }

    @Test("a song without a track to look lyrics up for asks for no lyrics work")
    func noLookupWithoutTrack() {
        let model = PartyFixtures.model(config: WireFixtures.partyConfigJSON(karaokeMode: true))
        // Before the slice arrives only the snapshot's item is known, without its track.
        model.apply(event: PartyFixtures.queueEvent(PartyFixtures.queueJSON()))
        #expect(model.currentEntry?.id == "qi5")
        #expect(model.pendingWork == .queue)
    }

    @Test("the next song's lyrics are warmed once, after the current song's are settled")
    func warmNext() {
        let model = PartyFixtures.model(config: WireFixtures.partyConfigJSON(karaokeMode: true))
        PartyFixtures.applyWindow(model, 3...8)
        #expect(model.takeEntryToWarmLyrics() == nil)
        model.applyLyrics(TrackLyrics(), itemId: "qi5")
        #expect(model.takeEntryToWarmLyrics()?.id == "qi6")
        #expect(model.takeEntryToWarmLyrics() == nil)
    }

    @Test("a next song with lyrics of its own is not warmed")
    func noWarmWithOwnLyrics() throws {
        let model = PartyFixtures.model(config: WireFixtures.partyConfigJSON(karaokeMode: true))
        let next = try JSONDecoder().decode(
            PartyQueueEntry.self,
            from: Data(
                WireFixtures.partyQueueItemJSON(
                    queueItemId: "qi6", index: 6, title: "Song 6",
                    metadata: #"{"images":[],"lyrics":"Own words"}"#
                ).utf8
            )
        )
        model.applyQueueWindow(
            PartyQueueWindow(
                queueId: PartyFixtures.queueId, offset: 3,
                entries: PartyFixtures.entries(3...5) + [next] + PartyFixtures.entries(7...8)
            ),
            generation: model.beginQueueFetch()
        )
        model.applyLyrics(TrackLyrics(), itemId: "qi5")
        #expect(model.takeEntryToWarmLyrics() == nil)
    }

    @Test("lyrics for a song that is no longer current are dropped")
    func staleLyrics() {
        let model = PartyFixtures.model(config: WireFixtures.partyConfigJSON(karaokeMode: true))
        PartyFixtures.applyWindow(model, 3...8)
        model.applyLyrics(TrackLyrics(synced: "[00:01.00]Hi"), itemId: "qi4")
        #expect(model.lyrics == .none)
    }

    @Test("untimed lyrics load as their non-blank lines")
    func plainLyrics() {
        let model = PartyFixtures.model(config: WireFixtures.partyConfigJSON(karaokeMode: true))
        PartyFixtures.applyWindow(model, 3...8)
        model.applyLyrics(TrackLyrics(plain: "Just words\n\n  More words \n"), itemId: "qi5")
        #expect(model.lyrics == .loaded(itemId: "qi5", .plain(["Just words", "More words"])))
    }

    @Test("a song without lyrics loads as no lyrics")
    func noLyrics() {
        let model = PartyFixtures.model(config: WireFixtures.partyConfigJSON(karaokeMode: true))
        PartyFixtures.applyWindow(model, 3...8)
        model.applyLyrics(TrackLyrics(), itemId: "qi5")
        #expect(model.lyrics == .loaded(itemId: "qi5", nil))
    }
}

@Suite("QR code generation")
struct QRCodeGeneratorTests {
    @Test("a non-empty payload produces an image")
    func producesImage() {
        #expect(QRCodeGenerator.image(from: "http://192.168.1.10:8095/?dashboard=X") != nil)
    }

    @Test("an empty payload produces no image")
    func emptyIsNil() {
        #expect(QRCodeGenerator.image(from: "") == nil)
    }
}
