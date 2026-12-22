import Foundation
import Testing

import MusicAssistantKit

@testable import MusicAssistant

@MainActor
@Suite("Transport capability gating")
struct TransportCapabilityTests {
    let now = Date(timeIntervalSince1970: 1_753_221_000)

    /// A live-radio queue item: no duration, so seeking is impossible.
    static let radioItemJSON = """
        {"queue_id":"ap1234567890ab","queue_item_id":"qr1","name":"FM Radio",\
        "duration":null,"media_item":{"item_id":"r1","provider":"library",\
        "name":"FM Radio","uri":"library://radio/1","media_type":"radio"},\
        "available":true}
        """

    private func decodePlayer(_ json: String) -> Player {
        try! JSONDecoder().decode(Player.self, from: Data(json.utf8))
    }

    private func decodeQueue(_ json: String) -> PlayerQueue {
        try! JSONDecoder().decode(PlayerQueue.self, from: Data(json.utf8))
    }

    private func makeModel(
        playerJSON: String = WireFixtures.playerJSON(),
        queueJSON: String = WireFixtures.playerQueueJSON()
    ) -> NowPlayingModel {
        let model = NowPlayingModel(playerId: "ap1234567890ab")
        model.applySnapshot(
            players: [decodePlayer(playerJSON)],
            queues: [decodeQueue(queueJSON)],
            now: now
        )
        return model
    }

    @Test("mid-queue enables previous, next and seek")
    func activeQueueBaseline() {
        let model = makeModel()
        let controls = model.controls
        #expect(controls.canPlayPause)
        #expect(controls.canPrevious)
        #expect(controls.canNext)
        #expect(controls.canSeek)
    }

    @Test("the last item in a queue disables next")
    func lastItemDisablesNext() {
        let model = makeModel(
            queueJSON: WireFixtures.playerQueueJSON(items: 4, currentIndex: 3)
        )
        #expect(model.controls.canPrevious)
        #expect(!model.controls.canNext)
    }

    @Test("a single live/radio stream hides previous and next")
    func singleRadioStreamHasNoSkip() {
        let model = makeModel(
            queueJSON: WireFixtures.playerQueueJSON(
                currentItem: Self.radioItemJSON, items: 1, currentIndex: 0
            )
        )
        #expect(!model.controls.canPrevious)
        #expect(!model.controls.canNext)
        #expect(!model.controls.canSeek)
    }

    @Test("a queued next item enables the next control")
    func nextItemEnablesNext() {
        let model = makeModel(
            queueJSON: WireFixtures.playerQueueJSON(nextItem: WireFixtures.nextQueueItemJSON)
        )
        #expect(model.controls.canNext)
    }

    @Test("play/pause needs items in the queue, not the player's pause feature")
    func playPauseNeedsItems() {
        let model = makeModel(
            playerJSON: WireFixtures.playerJSON(supportedFeatures: ["volume_set"])
        )
        #expect(model.controls.canPlayPause)
        #expect(model.controls.canPrevious)

        let empty = makeModel(
            queueJSON: WireFixtures.playerQueueJSON(currentItem: nil, items: 0, currentIndex: 0)
        )
        #expect(!empty.controls.canPlayPause)
    }

    @Test("live radio without a duration cannot seek")
    func radioCannotSeek() {
        let model = makeModel(
            queueJSON: WireFixtures.playerQueueJSON(currentItem: Self.radioItemJSON)
        )
        #expect(!model.controls.canSeek)
        #expect(model.seekTarget(delta: 15, now: now) == nil)
    }

    @Test("without an active queue the player's media and native features gate the controls")
    func externalSourceFallback() {
        let capable = makeModel(
            playerJSON: WireFixtures.playerJSON(
                activeSource: "aux-input",
                supportedFeatures: ["pause", "seek", "next_previous"]
            ),
            queueJSON: WireFixtures.playerQueueJSON(active: false)
        )
        #expect(capable.controls.canPlayPause)
        #expect(capable.controls.canPrevious)
        #expect(capable.controls.canNext)
        #expect(capable.controls.canSeek)

        let limited = makeModel(
            playerJSON: WireFixtures.playerJSON(
                activeSource: "aux-input", supportedFeatures: ["pause"]
            ),
            queueJSON: WireFixtures.playerQueueJSON(active: false)
        )
        #expect(limited.controls.canPlayPause)
        #expect(!limited.controls.canPrevious)
        #expect(!limited.controls.canNext)
        #expect(!limited.controls.canSeek)

        let silent = makeModel(
            playerJSON: WireFixtures.playerJSON(
                activeSource: "aux-input", supportedFeatures: ["pause"], hasCurrentMedia: false
            ),
            queueJSON: WireFixtures.playerQueueJSON(active: false)
        )
        #expect(!silent.controls.canPlayPause)
    }

    @Test("an unavailable or missing player offers no controls")
    func unavailablePlayer() {
        let model = makeModel(playerJSON: WireFixtures.playerJSON(available: false))
        #expect(model.controls == .none)
        let empty = NowPlayingModel(playerId: "ghost")
        empty.applySnapshot(players: [], queues: [], now: now)
        #expect(empty.controls == .none)
    }

    // MARK: - Active-source capability flags (frontend priority)

    /// A one-entry `source_list` whose sole source advertises the given flags.
    private func sourceListJSON(
        id: String = "spotify", canPlayPause: Bool, canSeek: Bool, canNextPrevious: Bool
    ) -> String {
        "[\(WireFixtures.playerSourceJSON(id: id, canPlayPause: canPlayPause, canSeek: canSeek, canNextPrevious: canNextPrevious))]"
    }

    @Test("an active source's flags override the queue/player fallback (enabled)")
    func activeSourceEnablesOverFallback() {
        // A single radio item at index 0 with only the pause feature would gate
        // every skip/seek off in the fallback tier...
        let model = makeModel(
            playerJSON: WireFixtures.playerJSON(
                activeSource: "spotify",
                supportedFeatures: ["pause"],
                sourceList: sourceListJSON(
                    canPlayPause: true, canSeek: true, canNextPrevious: true)
            ),
            queueJSON: WireFixtures.playerQueueJSON(
                currentItem: Self.radioItemJSON, items: 1, currentIndex: 0)
        )
        // ...but the active source advertises all capabilities, so they win.
        let c = model.controls
        #expect(c.canPlayPause)
        #expect(c.canPrevious)
        #expect(c.canNext)
        #expect(c.canSeek)
    }

    @Test("an active source's flags override the queue/player fallback (disabled)")
    func activeSourceDisablesOverFallback() {
        // Mid-queue with the full native feature set would enable everything...
        let model = makeModel(
            playerJSON: WireFixtures.playerJSON(
                activeSource: "spotify",
                supportedFeatures: ["pause", "seek", "next_previous"],
                sourceList: sourceListJSON(
                    canPlayPause: false, canSeek: false, canNextPrevious: false)
            )
        )
        // ...but the active source disables them all.
        let c = model.controls
        #expect(!c.canPlayPause)
        #expect(!c.canPrevious)
        #expect(!c.canNext)
        #expect(!c.canSeek)
    }

    @Test("seek follows the active source's can_seek flag")
    func seekFollowsActiveSource() {
        // Seekable source over an unseekable (no-duration) radio item.
        let seekable = makeModel(
            playerJSON: WireFixtures.playerJSON(
                activeSource: "spotify", supportedFeatures: ["pause"],
                sourceList: sourceListJSON(
                    canPlayPause: true, canSeek: true, canNextPrevious: false)
            ),
            queueJSON: WireFixtures.playerQueueJSON(
                currentItem: Self.radioItemJSON, items: 1, currentIndex: 0)
        )
        #expect(seekable.controls.canSeek)
        // Unseekable source over a 300s item the fallback would happily seek.
        let unseekable = makeModel(
            playerJSON: WireFixtures.playerJSON(
                activeSource: "spotify", supportedFeatures: ["pause", "seek"],
                sourceList: sourceListJSON(
                    canPlayPause: true, canSeek: false, canNextPrevious: false)
            )
        )
        #expect(!unseekable.controls.canSeek)
    }

    @Test("an active audio source takes priority over the player's active source")
    func audioSourceBeatsPlayerSource() {
        // The audio source plays in the player's own queue, which the source
        // list names under the player's id.
        let model = makeModel(
            playerJSON: WireFixtures.playerJSON(
                supportedFeatures: ["pause", "seek", "next_previous"],
                sourceList: sourceListJSON(
                    id: "ap1234567890ab", canPlayPause: false, canSeek: true,
                    canNextPrevious: false)
            ),
            queueJSON: WireFixtures.playerQueueJSON(
                currentItem: WireFixtures.audioSourceQueueItemJSON(
                    canPlayPause: true, canSeek: false, canNextPrevious: true))
        )
        // The audio source (current queue item) wins over the player source.
        let c = model.controls
        #expect(c.canPlayPause)  // audio source true vs player source false
        #expect(c.canNext)  // audio source true vs player source false
        #expect(c.canPrevious)
        #expect(!c.canSeek)  // audio source false vs player source true
    }

    @Test("a radio stream that reports its song offers no seeking through the queue's source")
    func radioSongNeverSeeks() {
        // A running queue is listed as a source that can seek, whatever it plays.
        let model = makeModel(
            playerJSON: WireFixtures.playerJSON(
                sourceList: sourceListJSON(
                    id: "ap1234567890ab", canPlayPause: true, canSeek: true,
                    canNextPrevious: true),
                currentMediaType: "radio"
            ),
            queueJSON: WireFixtures.playerQueueJSON(
                currentItem: Self.radioItemJSON, items: 1, currentIndex: 0)
        )
        #expect(model.presentation.hasProgressBar)
        #expect(model.controls.canNext)
        #expect(!model.controls.canSeek)
    }

    @Test("the queue's source offers seeking by the length the progress bar shows")
    func sourceSeekFollowsTimelineLength() {
        // The player has not reported its media yet; the queue item has a length.
        let model = makeModel(
            playerJSON: WireFixtures.playerJSON(
                sourceList: sourceListJSON(
                    id: "ap1234567890ab", canPlayPause: true, canSeek: true,
                    canNextPrevious: true),
                hasCurrentMedia: false
            )
        )
        #expect(model.presentation.hasProgressBar)
        #expect(model.controls.canSeek)
    }

    // MARK: - Live-stream Stop control (frontend PlayBtn showStop)

    @Test("a live radio surfaces Stop while it plays and Play once it stopped")
    func radioSurfacesStop() {
        let model = makeModel(
            playerJSON: WireFixtures.playerJSON(
                supportedFeatures: ["volume_set"], currentMediaType: "radio"),
            queueJSON: WireFixtures.playerQueueJSON(
                currentItem: Self.radioItemJSON, items: 1, currentIndex: 0)
        )
        let c = model.controls
        #expect(c.showStop)
        #expect(
            c.centerControl(playbackState: .playing) == .init(action: .stop, isStop: true))
        #expect(
            c.centerControl(playbackState: .idle) == .init(action: .playPause, isStop: false))
    }

    @Test("an audio source that can't pause surfaces Stop while playing")
    func unpausableAudioSourceSurfacesStop() {
        let model = makeModel(
            queueJSON: WireFixtures.playerQueueJSON(
                currentItem: WireFixtures.audioSourceQueueItemJSON(
                    canPlayPause: false, canSeek: false, canNextPrevious: true))
        )
        let c = model.controls
        #expect(c.showStop)
        #expect(!c.canPlayPause)
        #expect(c.centerControl(playbackState: .playing)?.action == .stop)
    }

    @Test("non-live media keeps play/pause, never Stop")
    func nonLiveKeepsPlayPause() {
        let c = makeModel().controls
        #expect(!c.showStop)
        #expect(c.canPlayPause)
        #expect(
            c.centerControl(playbackState: .playing) == .init(action: .playPause, isStop: false))
        #expect(
            c.centerControl(playbackState: .paused) == .init(action: .playPause, isStop: false))
    }
}

@MainActor
@Suite("Optimistic transport state")
struct OptimisticTransportTests {
    let now = Date(timeIntervalSince1970: 1_753_221_000)

    private func decodePlayer(_ json: String) -> Player {
        try! JSONDecoder().decode(Player.self, from: Data(json.utf8))
    }

    private func decodeQueue(_ json: String) -> PlayerQueue {
        try! JSONDecoder().decode(PlayerQueue.self, from: Data(json.utf8))
    }

    private func jsonValue(_ json: String) -> JSONValue {
        try! JSONDecoder().decode(JSONValue.self, from: Data(json.utf8))
    }

    private func makeModel() -> NowPlayingModel {
        let model = NowPlayingModel(playerId: "ap1234567890ab")
        model.applySnapshot(
            players: [decodePlayer(WireFixtures.playerJSON())],
            queues: [decodeQueue(WireFixtures.playerQueueJSON())],
            now: now
        )
        return model
    }

    @Test("play/pause toggles the effective state and freezes the anchor")
    func playPauseToggles() {
        let model = makeModel()
        #expect(model.effectivePlaybackState(now: now) == .playing)
        model.applyOptimistic(.playPause, now: now)
        #expect(model.effectivePlaybackState(now: now) == .paused)
        #expect(model.anchor?.isPlaying == false)
        #expect(model.anchor?.elapsed == 42.5)
        // Toggling again resumes from the frozen position.
        model.applyOptimistic(.playPause, now: now.addingTimeInterval(1))
        #expect(model.effectivePlaybackState(now: now.addingTimeInterval(1)) == .playing)
        #expect(model.anchor?.isPlaying == true)
    }

    @Test("an optimistic override expires when no server event confirms it")
    func optimisticExpires() {
        let model = makeModel()
        model.applyOptimistic(.playPause, now: now)
        #expect(model.effectivePlaybackState(now: now.addingTimeInterval(3)) == .paused)
        #expect(model.effectivePlaybackState(now: now.addingTimeInterval(5)) == .playing)
    }

    @Test("an authoritative queue update clears the optimistic override")
    func queueUpdateReconciles() {
        let model = makeModel()
        model.applyOptimistic(.playPause, now: now)
        #expect(model.optimisticState == .paused)
        model.apply(
            event: EventMessage(
                event: .queueUpdated, objectId: "ap1234567890ab",
                data: jsonValue(WireFixtures.playerQueueJSON(elapsed: 43.0))
            ),
            now: now.addingTimeInterval(0.5)
        )
        #expect(model.optimisticState == nil)
        #expect(model.effectivePlaybackState(now: now.addingTimeInterval(1)) == .playing)
    }

    @Test("time updates anchor against the effective (optimistic) state")
    func timeUpdateHonoursOptimisticPause() {
        let model = makeModel()
        model.applyOptimistic(.playPause, now: now)
        model.apply(
            event: EventMessage(
                event: .queueTimeUpdated, objectId: "ap1234567890ab", data: .double(44.0)
            ),
            now: now.addingTimeInterval(1)
        )
        #expect(model.anchor?.elapsed == 44.0)
        #expect(model.anchor?.isPlaying == false)
    }

    @Test("next/previous re-anchor progress at zero")
    func skipReanchors() {
        let model = makeModel()
        model.applyOptimistic(.next, now: now)
        #expect(model.anchor?.elapsed == 0)
        #expect(model.anchor?.isPlaying == true)
    }

    @Test("stop optimistically reflects idle and freezes the anchor")
    func stopGoesIdle() {
        let model = makeModel()
        #expect(model.effectivePlaybackState(now: now) == .playing)
        model.applyOptimistic(.stop, now: now)
        #expect(model.effectivePlaybackState(now: now) == .idle)
        #expect(model.anchor?.isPlaying == false)
    }

    @Test("seek re-anchors at the target position")
    func seekReanchors() {
        let model = makeModel()
        model.applyOptimistic(.seek(position: 120), now: now)
        #expect(model.anchor?.elapsed == 120)
        #expect(model.anchor?.capturedAt == now)
    }

    @Test("seek targets derive from the live position and clamp into the item")
    func seekTargets() {
        let model = makeModel()
        #expect(model.seekTarget(delta: 15, now: now) == 57.5)
        #expect(model.seekTarget(delta: -100, now: now) == 0)
        #expect(model.seekTarget(delta: 500, now: now) == 300)
    }

    @Test("presentation reflects a fresh optimistic pause")
    func presentationUsesOptimisticState() {
        let model = makeModel()
        model.applyOptimistic(.playPause, now: Date())
        #expect(model.presentation.playbackState == .paused)
    }
}

@MainActor
@Suite("Up Next presentation")
struct UpNextPresentationTests {
    let now = Date(timeIntervalSince1970: 1_753_221_000)

    private func makeModel(nextItem: String?) -> NowPlayingModel {
        let model = NowPlayingModel(playerId: "ap1234567890ab")
        model.applySnapshot(
            players: [
                try! JSONDecoder().decode(
                    Player.self, from: Data(WireFixtures.playerJSON().utf8)
                )
            ],
            queues: [
                try! JSONDecoder().decode(
                    PlayerQueue.self,
                    from: Data(WireFixtures.playerQueueJSON(nextItem: nextItem).utf8)
                )
            ],
            now: now
        )
        return model
    }

    @Test("a queued next item surfaces with title, artist and artwork")
    func upNextSurfaces() {
        let model = makeModel(nextItem: WireFixtures.nextQueueItemJSON)
        let upNext = model.presentation.upNext
        #expect(upNext == UpNextInfo(title: "Next Song", artistLine: "Artist Three"))
        let origin = URL(string: "http://192.168.1.10:8095")!
        let url = model.upNextArtworkURL(origin: origin)
        #expect(url?.absoluteString.hasPrefix("http://192.168.1.10:8095/imageproxy/") == true)
        #expect(url?.absoluteString.hasSuffix("?size=160") == true)
    }

    @Test("no next item means no Up Next element")
    func emptyUpNext() {
        let model = makeModel(nextItem: nil)
        #expect(model.presentation.upNext == nil)
        #expect(model.upNextArtworkURL(origin: URL(string: "http://192.168.1.10:8095")!) == nil)
    }
}
