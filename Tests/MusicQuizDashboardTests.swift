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

    /// A `music_quiz/public_state` result, as the initial fetch returns it.
    private func snapshot(
        _ phase: String, quizType: String = "guess_the_song", question: String? = nil
    ) -> QuizState {
        try! JSONDecoder().decode(
            QuizState.self,
            from: Data(
                WireFixtures.quizPublicStateJSON(
                    phase: phase, quizType: quizType, question: question
                ).utf8
            )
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

    @Test("the initial state renders a lobby before any event arrives")
    func initialLobbyRenders() {
        let model = MusicQuizDashboardModel()
        model.applyInitialState(snapshot("lobby"))
        #expect(model.hasSnapshot)
        #expect(model.phase == .lobby)
        #expect(model.gameName == "Friday Night Quiz")
        #expect(model.quizType == "guess_the_song")
        #expect(model.roundCount == 5)
        #expect(model.playerCount == 2)
        #expect(model.leaderboard.map(\.name) == ["Alice", "Bob"])
        #expect(model.currentRound == nil)
    }

    @Test("a cold launch mid-round renders the running round without any event")
    func coldLaunchMidRoundRenders() {
        let model = MusicQuizDashboardModel()
        model.applyInitialState(
            snapshot("answering", quizType: "trivia", question: "Who sang this in 1975?")
        )
        // No event has been applied — everything below comes from the fetch.
        #expect(model.phase == .answering)
        #expect(model.roundLabel == "Round 3 of 5")
        #expect(model.currentRound?.question == "Who sang this in 1975?")
        #expect(
            model.currentRound?.suggestions?.map(\.label) == [
                "Bohemian Rhapsody", "We Will Rock You", "Somebody to Love", "Don't Stop Me Now",
            ]
        )
        #expect(model.currentRound?.deadline == 1_753_221_030.0)
        #expect(model.playerCount == 2)
        #expect(model.leaderboard.map(\.name) == ["Alice", "Bob"])
        #expect(model.leaderboard.first?.answered == true)
        // Unrevealed: the correct option stays protected.
        #expect(model.currentRound?.correctSuggestionId == nil)
    }

    @Test("a nil initial state means no game exists")
    func nilInitialStateMeansNoGame() {
        let model = MusicQuizDashboardModel()
        model.applyInitialState(nil)
        #expect(model.hasSnapshot)
        #expect(model.state == nil)
        #expect(model.phase == .unknown)
        #expect(model.playerCount == 0)
    }

    @Test("state reduces through answering, reveal, scores and finished")
    func reductionThroughPhases() {
        let model = MusicQuizDashboardModel()
        model.applyInitialState(snapshot("lobby"))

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
        model.applyInitialState(snapshot("answering"))
        model.apply(event: updated("answering"))
        #expect(model.state != nil)

        let removed = model.apply(event: event(WireFixtures.quizGameRemovedEventJSON()))
        #expect(removed)
        #expect(model.isRemoved)
        #expect(model.state == nil)
    }

    @Test("a reconnect re-fetch replaces the state before later events apply")
    func reconnectRefetch() {
        let model = MusicQuizDashboardModel()
        model.applyInitialState(snapshot("lobby"))
        model.apply(event: updated("answering"))
        #expect(model.phase == .answering)

        // Reconnect: the fresh fetch runs before events flow again, so the
        // display is already on the round the game moved to while offline.
        model.applyInitialState(snapshot("reveal"))
        #expect(model.hasSnapshot)
        #expect(model.phase == .reveal)
        #expect(model.currentRound?.correctSuggestionId == "s1")
        // A later event still applies on top.
        model.apply(event: updated("finished"))
        #expect(model.phase == .finished)
    }

    @Test("a failed re-fetch keeps the previous state and still admits events")
    func failedRefetchKeepsState() {
        let model = MusicQuizDashboardModel()
        model.applyInitialState(snapshot("answering"))
        let before = model.state

        model.markSnapshotUnavailable()
        #expect(model.hasSnapshot)
        #expect(model.state == before)

        model.apply(event: updated("reveal"))
        #expect(model.phase == .reveal)
    }

    @Test("a non-quiz event does not disturb the state")
    func nonQuizEventIgnored() {
        let model = MusicQuizDashboardModel()
        model.applyInitialState(snapshot("answering"))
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
