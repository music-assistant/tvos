import Foundation
import Testing

@testable import MusicAssistantKit

@Suite("Music Quiz event decoding")
struct MusicQuizEventTests {
    private func event(_ json: String) throws -> EventMessage {
        let message = IncomingMessage.parse(json)
        guard case .event(let event) = message else {
            Issue.record("expected an event message")
            throw MAClientError.invalidGreeting
        }
        return event
    }

    @Test("a game_updated provider event decodes the public state")
    func gameUpdatedDecodes() throws {
        let event = try event(WireFixtures.quizGameUpdatedEventJSON(phase: "answering"))
        guard case .updated(let state) = event.musicQuizEvent() else {
            Issue.record("expected an updated event")
            return
        }
        #expect(state.phase == .answering)
        #expect(state.name == "Friday Night Quiz")
        #expect(state.quizType == "guess_the_song")
        #expect(state.answerType == .multipleChoice)
        #expect(state.roundCount == 5)
        #expect(state.currentRound?.suggestions?.count == 4)
        // Unrevealed: the correct option and answer stay protected.
        #expect(state.currentRound?.correctSuggestionId == nil)
        #expect(state.currentRound?.answerLabel == nil)
        #expect(state.players.first?.name == "Alice")
        #expect(state.players.first?.score == 30)
    }

    @Test("a revealed round exposes the correct answer and per-player results")
    func revealDecodes() throws {
        let event = try event(WireFixtures.quizGameUpdatedEventJSON(phase: "reveal"))
        guard case .updated(let state) = event.musicQuizEvent() else {
            Issue.record("expected an updated event")
            return
        }
        #expect(state.phase == .reveal)
        #expect(state.currentRound?.correctSuggestionId == "s1")
        #expect(state.currentRound?.answerLabel == "Bohemian Rhapsody")
        #expect(state.currentRound?.imageUrl == "/imageproxy/quiz42?size=512")
        let alice = state.players.first { $0.name == "Alice" }
        #expect(alice?.lastAnswer?.correct == true)
        #expect(alice?.lastAnswer?.points == 10)
    }

    @Test("a game_removed provider event decodes to .removed")
    func gameRemovedDecodes() throws {
        let event = try event(WireFixtures.quizGameRemovedEventJSON())
        #expect(event.musicQuizEvent() == .removed)
    }

    @Test("an unrelated provider event is not a quiz event")
    func unrelatedProviderEventIgnored() throws {
        let event = try event(
            WireFixtures.eventJSON(
                event: "provider_event", objectId: "other--x",
                data: "{\"event\":\"something_else\",\"value\":1}"
            )
        )
        #expect(event.musicQuizEvent() == nil)
    }

    @Test("a non-provider event is not a quiz event")
    func nonProviderEventIgnored() throws {
        let event = try event(
            WireFixtures.eventJSON(
                event: "queue_updated", objectId: "ap1",
                data: WireFixtures.playerQueueJSON()
            )
        )
        #expect(event.musicQuizEvent() == nil)
    }
}

@Suite("Music Quiz state/info decoding + client")
struct MusicQuizInfoTests {
    private let origin = URL(string: "http://192.168.1.10:8095")!

    /// A connection that replies to every command with the given result JSON.
    private func connected(replying resultJSON: String) async throws -> (
        MAWebSocketClient, MockConnection
    ) {
        let connection = MockConnection(greeting: WireFixtures.serverInfoJSON)
        connection.onSend { text, connection in
            guard let command = SentCommand.parse(text) else { return }
            connection.push(
                MockReplies.success(messageId: command.messageId, resultJSON: resultJSON)
            )
        }
        let client = MAWebSocketClient(transport: MockTransport(connections: [connection]))
        _ = try await client.connect(origin: origin)
        return (client, connection)
    }

    @Test("publicState() requests music_quiz/public_state and decodes a full state")
    func publicStateDecodes() async throws {
        let (client, connection) = try await connected(
            replying: WireFixtures.quizPublicStateJSON(phase: "answering")
        )
        let state = try await MusicQuizDashboardClient(connection: client).publicState()
        #expect(
            connection.sent.last.flatMap(SentCommand.parse)?.command == "music_quiz/public_state"
        )
        // The display is not a participant: the command carries no player id.
        #expect(connection.sent.last.flatMap(SentCommand.parse)?.args == nil)
        #expect(state?.phase == .answering)
        #expect(state?.name == "Friday Night Quiz")
        #expect(state?.quizType == "guess_the_song")
        #expect(state?.answerType == .multipleChoice)
        #expect(state?.roundCount == 5)
        #expect(state?.answerDuration == 30)
        #expect(state?.suggestionCount == 4)
        #expect(state?.players.map(\.name) == ["Alice", "Bob"])
        #expect(state?.currentRound?.roundIndex == 2)
        #expect(state?.currentRound?.deadline == 1_753_221_030.0)
        #expect(state?.currentRound?.suggestions?.count == 4)
        // Unrevealed: the correct option and answer stay protected.
        #expect(state?.currentRound?.correctSuggestionId == nil)
        #expect(state?.currentRound?.answerLabel == nil)
    }

    @Test("publicState() exposes the revealed answer once the round is revealed")
    func publicStateRevealDecodes() async throws {
        let (client, _) = try await connected(
            replying: WireFixtures.quizPublicStateJSON(phase: "reveal")
        )
        let state = try await MusicQuizDashboardClient(connection: client).publicState()
        #expect(state?.phase == .reveal)
        #expect(state?.currentRound?.correctSuggestionId == "s1")
        #expect(state?.currentRound?.answerLabel == "Bohemian Rhapsody")
        #expect(state?.currentRound?.imageUrl == "/imageproxy/quiz42?size=512")
        #expect(state?.players.first?.lastAnswer?.points == 10)
    }

    @Test("publicState() returns nil when no game exists")
    func publicStateNull() async throws {
        let (client, connection) = try await connected(replying: "null")
        let state = try await MusicQuizDashboardClient(connection: client).publicState()
        #expect(state == nil)
        #expect(
            connection.sent.last.flatMap(SentCommand.parse)?.command == "music_quiz/public_state"
        )
    }

    @Test("music_quiz/info decodes into QuizGameInfo")
    func infoDecodes() throws {
        let info = try JSONDecoder().decode(
            QuizGameInfo.self,
            from: Data(WireFixtures.quizGameInfoJSON(phase: "answering", playerCount: 3).utf8)
        )
        #expect(info.name == "Friday Night Quiz")
        #expect(info.phase == .answering)
        #expect(info.quizType == "guess_the_song")
        #expect(info.answerType == .multipleChoice)
        #expect(info.playerCount == 3)
        #expect(info.roundCount == 5)
        #expect(info.suggestionCount == 4)
    }

    @Test("gameInfo() requests music_quiz/info; a null result means no game")
    func gameInfoNull() async throws {
        let connection = MockConnection(greeting: WireFixtures.serverInfoJSON)
        connection.onSend { text, connection in
            guard let command = SentCommand.parse(text) else { return }
            connection.push(MockReplies.success(messageId: command.messageId, resultJSON: "null"))
        }
        let client = MAWebSocketClient(transport: MockTransport(connections: [connection]))
        _ = try await client.connect(origin: origin)
        let info = try await MusicQuizDashboardClient(connection: client).gameInfo()
        #expect(info == nil)
        #expect(connection.sent.last.flatMap(SentCommand.parse)?.command == "music_quiz/info")
    }

    @Test("gameInfo() decodes a present game")
    func gameInfoPresent() async throws {
        let connection = MockConnection(greeting: WireFixtures.serverInfoJSON)
        connection.onSend { text, connection in
            guard let command = SentCommand.parse(text) else { return }
            connection.push(
                MockReplies.success(
                    messageId: command.messageId,
                    resultJSON: WireFixtures.quizGameInfoJSON(phase: "lobby")
                )
            )
        }
        let client = MAWebSocketClient(transport: MockTransport(connections: [connection]))
        _ = try await client.connect(origin: origin)
        let info = try await MusicQuizDashboardClient(connection: client).gameInfo()
        #expect(info?.phase == .lobby)
        #expect(info?.name == "Friday Night Quiz")
    }
}

@Suite("Music Quiz decoding per game type")
struct MusicQuizGameTypeDecodingTests {
    private func state(_ json: String) throws -> QuizState {
        try JSONDecoder().decode(QuizState.self, from: Data(json.utf8))
    }

    @Test("a timeline round decodes the shared timeline and placement progress")
    func timelineAnswering() throws {
        let state = try state(WireFixtures.quizTimelineStateJSON(phase: "answering"))
        #expect(state.answerType == .timeline)
        #expect(state.joinUrl == "http://mass.local:8095/?join=ABCDEFGH2345")
        #expect(state.currentRound?.timeline?.map(\.releaseYear) == [1975, 1999])
        #expect(state.currentRound?.revealedEntry == nil)
        #expect(state.players.map(\.placed) == [true, true])
        #expect(state.players.map(\.answered) == [true, false])
    }

    @Test("a revealed timeline round sums the placement and bonus points")
    func timelineReveal() throws {
        let state = try state(WireFixtures.quizTimelineStateJSON(phase: "reveal"))
        let round = try #require(state.currentRound)
        #expect(round.revealedEntry?.title == "Smalltown Boy")
        #expect(round.timeline?.count == 3)
        #expect(round.fastest == QuizFastestAnswer(name: "Alice", seconds: 6.2))
        #expect(round.result == QuizRoundResult(correct: 1, total: 2))
        let alice = try #require(state.players.first?.lastAnswer)
        #expect(alice.totalPoints == 1250)
        #expect(alice.isCorrect)
        let bob = try #require(state.players.last?.lastAnswer)
        #expect(bob.totalPoints == 0)
        #expect(!bob.isCorrect)
    }

    @Test("a title-reveal round decodes the masked title and hint progress")
    func hintTextAnswering() throws {
        let state = try state(WireFixtures.quizHintTextStateJSON(phase: "answering"))
        #expect(state.answerType == .hintText)
        #expect(state.name == nil)
        let round = try #require(state.currentRound)
        #expect(round.mask == ["H", nil, nil, " ", nil, "u", nil, nil, "!"])
        #expect(round.revealedCount == 2)
        #expect(round.hintCount == 5)
        #expect(round.allowedTypos == 1)
        #expect(state.players.map(\.solvedRank) == [nil, 1])
    }

    @Test("a revealed title-reveal round exposes the title and each result")
    func hintTextReveal() throws {
        let state = try state(WireFixtures.quizHintTextStateJSON(phase: "reveal"))
        #expect(state.currentRound?.mask?.compactMap { $0 }.joined() == "Hey Jude!")
        #expect(state.currentRound?.answerLabel == "The Beatles - Hey Jude!")
        #expect(state.players.map { $0.lastAnswer?.totalPoints } == [0, 905])
        #expect(state.players.map { $0.lastAnswer?.isCorrect } == [false, true])
    }

    @Test("a finished game decodes its awards and keeps unknown kinds apart")
    func finishedAwards() throws {
        let state = try state(WireFixtures.quizFinishedStateJSON())
        #expect(state.phase == .finished)
        #expect(
            state.awards.map(\.kind) == [.fastest, .mostCorrect, .streak, .closestCall, .unknown]
        )
        #expect(state.awards.first { $0.kind == .streak }?.names == ["Alice", "Bob"])
        #expect(state.awards.first?.value == 2.14)
        #expect(state.currentRound?.fastest?.name == "Alice")
    }

    @Test("preparing and the join address default when the server leaves them out")
    func optionalGameFields() throws {
        let state = try state(WireFixtures.quizPublicStateJSON(phase: "lobby"))
        #expect(!state.preparing)
        #expect(state.joinUrl == nil)
        #expect(state.awards.isEmpty)
        let preparing = try self.state(
            WireFixtures.quizPublicStateJSON(phase: "lobby")
                .replacingOccurrences(of: "\"players\":", with: "\"preparing\":true,\"players\":")
        )
        #expect(preparing.preparing)
    }

    @Test("a malformed display-only field is dropped instead of failing the state")
    func malformedDecorativeFields() throws {
        let json = WireFixtures.quizFinishedStateJSON()
            .replacingOccurrences(
                of: #""fastest":{"name":"Alice","seconds":2.14}"#, with: #""fastest":"Alice""#
            )
            .replacingOccurrences(of: #""value":2.14}"#, with: #""value":"quick"}"#)
            .replacingOccurrences(of: #""points":900"#, with: #""points":"lots""#)
        let state = try state(json)
        #expect(state.phase == .finished)
        #expect(state.currentRound?.fastest == nil)
        #expect(state.awards.isEmpty)
        #expect(state.players.first?.lastAnswer?.points == nil)
        #expect(state.players.first?.lastAnswer?.correct == true)
        #expect(state.players.count == 2)
    }

    @Test("an unknown answer type still decodes the common round fields")
    func unknownAnswerType() throws {
        let json = WireFixtures.quizPublicStateJSON(phase: "answering", question: "Which year?")
            .replacingOccurrences(of: "\"multiple_choice\"", with: "\"slider\"")
            .replacingOccurrences(of: "\"guess_the_song\"", with: "\"year_guess\"")
        let state = try state(json)
        #expect(state.answerType == .unknown)
        #expect(state.quizType == "year_guess")
        #expect(state.currentRound?.question == "Which year?")
        #expect(state.currentRound?.deadline == 1_753_221_030.0)
    }
}
