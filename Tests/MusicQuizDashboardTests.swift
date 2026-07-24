import Foundation
import Testing

import MusicAssistantKit

@testable import MusicAssistant

@MainActor
@Suite("Music Quiz state reduction")
struct MusicQuizDashboardModelTests {
    private func event(_ json: String) -> EventMessage {
        guard case .event(let event) = IncomingMessage.parse(json) else {
            fatalError("fixture must parse as an event")
        }
        return event
    }

    private func updated(_ phase: String) -> EventMessage {
        event(WireFixtures.quizGameUpdatedEventJSON(phase: phase))
    }

    private func info(_ phase: String) -> QuizGameInfo {
        try! JSONDecoder().decode(
            QuizGameInfo.self, from: Data(WireFixtures.quizGameInfoJSON(phase: phase).utf8)
        )
    }

    @Test("events before the initial fetch are dropped")
    func eventsBeforeSnapshotDropped() {
        let model = MusicQuizDashboardModel()
        let removed = model.apply(event: updated("answering"))
        #expect(!removed)
        #expect(model.state == nil)
        #expect(!model.hasSnapshot)
    }

    @Test("the initial info renders a lobby before any event arrives")
    func initialInfoRenders() {
        let model = MusicQuizDashboardModel()
        model.applyInitialState(info: info("lobby"))
        #expect(model.hasSnapshot)
        #expect(model.phase == .lobby)
        #expect(model.gameName == "Friday Night Quiz")
        #expect(model.roundCount == 5)
        #expect(model.playerCount == 2)
        #expect(model.state == nil)
    }

    @Test("state reduces through answering, reveal, scores and finished")
    func reductionThroughPhases() {
        let model = MusicQuizDashboardModel()
        model.applyInitialState(info: info("lobby"))

        model.apply(event: updated("answering"))
        #expect(model.phase == .answering)
        #expect(model.currentRound?.suggestions?.count == 4)
        #expect(model.currentRound?.correctSuggestionId == nil)
        #expect(model.roundLabel == "Round 3 of 5")

        model.apply(event: updated("reveal"))
        #expect(model.phase == .reveal)
        #expect(model.currentRound?.correctSuggestionId == "s1")
        #expect(model.currentRound?.answerLabel == "Bohemian Rhapsody")
        // Scores/leaderboard are ordered highest first.
        #expect(model.leaderboard.map(\.name) == ["Alice", "Bob"])
        #expect(model.leaderboard.first?.score == 30)
        #expect(model.leaderboard.first?.lastAnswer?.points == 10)

        model.apply(event: updated("finished"))
        #expect(model.phase == .finished)
        #expect(model.winners.map(\.name) == ["Alice"])
    }

    @Test("a game_removed event signals a return to idle")
    func removedSignalsIdle() {
        let model = MusicQuizDashboardModel()
        model.applyInitialState(info: info("answering"))
        model.apply(event: updated("answering"))
        #expect(model.state != nil)

        let removed = model.apply(event: event(WireFixtures.quizGameRemovedEventJSON()))
        #expect(removed)
        #expect(model.isRemoved)
        #expect(model.state == nil)
    }

    @Test("a reconnect re-fetch keeps the model live for later events")
    func reconnectRefetch() {
        let model = MusicQuizDashboardModel()
        model.applyInitialState(info: info("lobby"))
        model.apply(event: updated("answering"))
        #expect(model.phase == .answering)

        // Reconnect: a fresh info fetch runs before events flow again.
        model.applyInitialState(info: info("answering"))
        #expect(model.hasSnapshot)
        // A later event still applies.
        model.apply(event: updated("reveal"))
        #expect(model.phase == .reveal)
        #expect(model.currentRound?.correctSuggestionId == "s1")
    }

    @Test("a non-quiz event does not disturb the state")
    func nonQuizEventIgnored() {
        let model = MusicQuizDashboardModel()
        model.applyInitialState(info: info("answering"))
        model.apply(event: updated("answering"))
        let before = model.state
        model.apply(
            event: event(
                WireFixtures.eventJSON(
                    event: "queue_updated", objectId: "ap1",
                    data: WireFixtures.playerQueueJSON()
                )
            )
        )
        #expect(model.state == before)
    }
}
