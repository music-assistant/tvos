import Foundation
import SwiftUI
import Testing

import MusicAssistantKit

@testable import MusicAssistant

@Suite("Now Playing interaction reducer")
struct NowPlayingInteractionTests {
    private let full = TransportCapabilities(
        canPlayPause: true, canPrevious: true, canNext: true, canSeek: true
    )
    private let skipOnly = TransportCapabilities(
        canPlayPause: false, canPrevious: true, canNext: true, canSeek: false
    )
    private let playPauseOnly = TransportCapabilities(
        canPlayPause: true, canPrevious: false, canNext: false, canSeek: false
    )
    /// A live/radio stream: no pause, but a Stop is offered while playing.
    private let liveStream = TransportCapabilities(
        canPlayPause: false, showStop: true, canPrevious: false, canNext: false, canSeek: false
    )

    @Test("swiping down opens the picker when more than one player is switchable")
    func downOpensPicker() {
        let outcome = NowPlayingInteraction.onMove(
            .down, overlay: .none, controls: full, canPickPlayers: true
        )
        #expect(outcome == .init(overlay: .picker, action: nil))
    }

    @Test("swiping down does nothing for a single-player (guest) session")
    func downNoPickerWhenSinglePlayer() {
        let outcome = NowPlayingInteraction.onMove(
            .down, overlay: .none, controls: full, canPickPlayers: false
        )
        #expect(outcome == .init(overlay: .none, action: nil))
    }

    @Test("swiping up reveals the transport bar when anything is controllable")
    func upRevealsTransport() {
        #expect(
            NowPlayingInteraction.onMove(.up, overlay: .none, controls: full, canPickPlayers: true)
                == .init(overlay: .transport, action: nil)
        )
        #expect(
            NowPlayingInteraction.onMove(
                .up, overlay: .none, controls: .none, canPickPlayers: true
            ) == .init(overlay: .none, action: nil)
        )
    }

    @Test("horizontal swipes skip tracks, gated by capability, staying ambient")
    func horizontalSkips() {
        #expect(
            NowPlayingInteraction.onMove(
                .left, overlay: .none, controls: full, canPickPlayers: false
            ) == .init(overlay: .none, action: .previous)
        )
        #expect(
            NowPlayingInteraction.onMove(
                .right, overlay: .none, controls: full, canPickPlayers: false
            ) == .init(overlay: .none, action: .next)
        )
        // No next/previous capability: swallow the skip.
        #expect(
            NowPlayingInteraction.onMove(
                .left, overlay: .none, controls: playPauseOnly, canPickPlayers: false
            ) == .init(overlay: .none, action: nil)
        )
        #expect(
            NowPlayingInteraction.onMove(
                .right, overlay: .none, controls: playPauseOnly, canPickPlayers: false
            ) == .init(overlay: .none, action: nil)
        )
    }

    @Test("an open overlay owns its own focus; ambient moves become inert")
    func overlayOwnsFocus() {
        // While the picker is up, horizontal swipes must not skip tracks.
        #expect(
            NowPlayingInteraction.onMove(
                .left, overlay: .picker, controls: full, canPickPlayers: true
            ) == .init(overlay: .picker, action: nil)
        )
        // While the transport bar is up, its buttons own left/right navigation.
        #expect(
            NowPlayingInteraction.onMove(
                .right, overlay: .transport, controls: full, canPickPlayers: true
            ) == .init(overlay: .transport, action: nil)
        )
    }

    @Test("the play/pause button toggles and reveals the transport bar")
    func playPauseFromAmbient() {
        #expect(
            NowPlayingInteraction.onPlayPause(
                overlay: .none, controls: full, playbackState: .playing)
                == .init(overlay: .transport, action: .playPause)
        )
    }

    @Test("play/pause keeps the picker focused instead of stealing to transport")
    func playPauseKeepsPicker() {
        #expect(
            NowPlayingInteraction.onPlayPause(
                overlay: .picker, controls: full, playbackState: .playing)
                == .init(overlay: .picker, action: .playPause)
        )
    }

    @Test("play/pause is inert when the player cannot pause")
    func playPauseGated() {
        #expect(
            NowPlayingInteraction.onPlayPause(
                overlay: .none, controls: skipOnly, playbackState: .playing)
                == .init(overlay: .none, action: nil)
        )
    }

    @Test("play/pause stops a playing live stream and reveals the transport bar")
    func playPauseStopsLiveStream() {
        #expect(
            NowPlayingInteraction.onPlayPause(
                overlay: .none, controls: liveStream, playbackState: .playing)
                == .init(overlay: .transport, action: .stop)
        )
        // Paused with no pause feature has nothing to dispatch.
        #expect(
            NowPlayingInteraction.onPlayPause(
                overlay: .none, controls: liveStream, playbackState: .paused)
                == .init(overlay: .none, action: nil)
        )
    }

    @Test("select reveals the transport bar only when controls exist")
    func selectReveals() {
        #expect(
            NowPlayingInteraction.onSelect(controls: full)
                == .init(overlay: .transport, action: nil)
        )
        #expect(
            NowPlayingInteraction.onSelect(controls: .none)
                == .init(overlay: .none, action: nil)
        )
    }
}

@MainActor
@Suite("App-level transport wiring")
struct AppTransportWiringTests {
    /// An app state whose session signed in with `role`; nil leaves it signed out.
    private func makeAppState(role: String? = "user") -> AppState {
        let appState = AppState(
            tokenStore: InMemoryTokenStore(),
            defaults: UserDefaults(suiteName: "test-\(UUID().uuidString)")!
        )
        if let role {
            appState.handleSessionStatus(
                .connected(
                    serverInfo: Self.serverInfo,
                    auth: Self.auth(mode: .guest, user: MAUser(userId: "u1", role: role))
                )
            )
        }
        return appState
    }

    private func decodePlayer(_ json: String) -> Player {
        try! JSONDecoder().decode(Player.self, from: Data(json.utf8))
    }

    private func decodeQueue(_ json: String) -> PlayerQueue {
        try! JSONDecoder().decode(PlayerQueue.self, from: Data(json.utf8))
    }

    /// A live-radio queue item: no duration, so seeking is impossible.
    private static let radioItemJSON = """
        {"queue_id":"ap1234567890ab","queue_item_id":"qr1","name":"FM Radio",\
        "duration":null,"media_item":{"item_id":"r1","provider":"library",\
        "name":"FM Radio","uri":"library://radio/1","media_type":"radio"},\
        "available":true}
        """

    private static let serverInfo = ServerInfo(
        serverId: "srv1", serverVersion: "2.14.0",
        schemaVersion: 38, minSupportedSchemaVersion: 28
    )

    private static func auth(mode: AuthMode, user: MAUser?) -> AuthOutcome {
        AuthOutcome(mode: mode, token: "jwt", user: user)
    }

    private func snapshot(_ appState: AppState, queueJSON: String) {
        appState.selectPlayer("ap1234567890ab")
        appState.nowPlaying?.applySnapshot(
            players: [decodePlayer(WireFixtures.playerJSON(state: "paused"))],
            queues: [decodeQueue(queueJSON)],
            now: Date()
        )
    }

    @Test("optimistic state is applied even without a live connection")
    func optimisticWithoutSession() {
        let appState = makeAppState()
        snapshot(appState, queueJSON: WireFixtures.playerQueueJSON(state: "paused"))
        appState.sendTransport(.playPause)
        // A paused snapshot flips to playing purely from the optimistic override.
        #expect(appState.nowPlaying?.effectivePlaybackState(now: Date()) == .playing)
    }

    @Test("a guest viewer cannot send transport, not even optimistically")
    func guestSendsNoTransport() {
        let appState = makeAppState(role: "guest")
        snapshot(appState, queueJSON: WireFixtures.playerQueueJSON(state: "paused"))
        appState.sendTransport(.playPause)
        appState.sendSeekRelative(15)
        #expect(!appState.canControlPlayers)
        #expect(appState.nowPlaying?.effectivePlaybackState(now: Date()) == .paused)
        #expect(appState.nowPlaying?.anchor?.elapsed == 42.5)
    }

    @Test("a signed-in member keeps transport control")
    func memberKeepsTransport() {
        let appState = makeAppState(role: "user")
        snapshot(appState, queueJSON: WireFixtures.playerQueueJSON(state: "paused"))
        appState.sendTransport(.playPause)
        #expect(appState.canControlPlayers)
        #expect(appState.nowPlaying?.effectivePlaybackState(now: Date()) == .playing)
    }

    @Test("no transport before a session has signed in")
    func signedOutSendsNoTransport() {
        let appState = makeAppState(role: nil)
        snapshot(appState, queueJSON: WireFixtures.playerQueueJSON(state: "paused"))
        appState.sendTransport(.playPause)
        #expect(!appState.canControlPlayers)
        #expect(appState.nowPlaying?.effectivePlaybackState(now: Date()) == .paused)
    }

    @Test("the control permission ends with its session")
    func permissionEndsWithSession() {
        let appState = makeAppState(role: "user")
        #expect(appState.canControlPlayers)
        appState.dismissToHome()
        #expect(!appState.canControlPlayers)
    }

    @Test("without a user in the sign-in answer only a saved account may control")
    func missingUserFollowsAuthMode() {
        let appState = makeAppState(role: nil)
        appState.handleSessionStatus(
            .connected(serverInfo: Self.serverInfo, auth: Self.auth(mode: .durable, user: nil))
        )
        #expect(appState.canControlPlayers)
        appState.handleSessionStatus(
            .connected(serverInfo: Self.serverInfo, auth: Self.auth(mode: .guest, user: nil))
        )
        #expect(!appState.canControlPlayers)
    }

    @Test("a relative seek resolves to an absolute optimistic position")
    func relativeSeekResolvesAbsolute() {
        let appState = makeAppState()
        // Paused freezes the anchor at 42.5s, so the target is deterministic.
        snapshot(appState, queueJSON: WireFixtures.playerQueueJSON(state: "paused"))
        appState.sendSeekRelative(15)
        #expect(appState.nowPlaying?.anchor?.elapsed == 57.5)
    }

    @Test("a relative seek is a no-op on an unseekable live-radio item")
    func relativeSeekNoOpForRadio() {
        let appState = makeAppState()
        snapshot(
            appState,
            queueJSON: WireFixtures.playerQueueJSON(state: "paused", currentItem: Self.radioItemJSON)
        )
        let before = appState.nowPlaying?.anchor
        appState.sendSeekRelative(15)
        #expect(appState.nowPlaying?.anchor == before)
    }
}
