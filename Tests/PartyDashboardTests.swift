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
